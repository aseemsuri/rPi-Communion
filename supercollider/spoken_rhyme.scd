// Spoken rhyme — two samplers, six spoken lines each.
// Hold a sensor: its sampler starts on a random line, then plays on in order,
// wrapping round, for as long as it's held. Release: fades out.
// Moving between the two sensors splices a new rhyme from both sets of lines.
// A synthesised wind bed plays continuously underneath, with a generative
// piano melody and bass; piano, bass and voices each send to a shared reverb.
//
// Lines are loaded from one folder per sampler, in filename order
// (01.wav ... 06.wav). Python sends /touchN (0-100) to this script locally.

(
// ========== TUNING PARAMETERS ==========
~totalVol = 1.0;  // Master volume (0.0-1.0); also set via /masterVol OSC from Python

~sensors = [3, 9];  // Electrode for sampler A, sampler B (holding either also shifts the scale)

~sampleDirs = [
    "/home/pi/communion-project/supercollider/samples/rhymeA/",
    "/home/pi/communion-project/supercollider/samples/rhymeB/"
];

~onThresh  = 1.0;   // /touchN above this = pressed
~offThresh = 0.5;   // /touchN below this = released

~lineGap   = 0.15;  // Seconds of silence between lines while held
~atk       = 0.01;
~rel       = 0.3;   // Fade-out on release
~amp       = [0.8, 0.8];

~exclusive = false; // true = pressing one sensor silences the other

// Wind bed — runs continuously under the voices
~windAmp   = 0.4;   // 0 = off
~windGust  = 0.6;   // 0 = steady, 1 = strong gusts dropping to near silence
~windLo    = 250;   // Hz — range the wind's colour drifts through
~windHi    = 1200;

// Piano (MdaPiano, from sc3-plugins) — the sequence itself is the Pdef(\melody) below
~pianoAmp  = 1.0;   // 0 = off

// Melody scale: minor pentatonic at rest, major while either sensor is held
~scaleRest    = Scale.minorPentatonic;
~scalePressed = Scale.majorPentatonic;
~curScale     = ~scaleRest;

// Bass under the melody: holds I, IV or V until the next change
~bassAmp   = 0.35;  // 0 = off
~bassRoot  = 48;    // MIDI note of the key's root in the bass (36 = C2, 48 = C3 — small transducers barely reproduce below ~150 Hz)
~bassSteps = [0, 5, 7, 12, 17, 19];  // I, IV, V — semitones above ~bassRoot
~bassEvery = [3, 5];     // Change every 3-5 melody notes

// Reverb (JPverb) — each source plays dry and sends its own amount to the
// reverb; wind stays dry. Sends are read per note/line, so changes apply live.
~melodySend   = 0.5;   // Piano melody → reverb (0-1)
~bassSend     = 0.3;   // Bass note → reverb
~voiceSend    = 0.2;  // Spoken lines → reverb
~reverbReturn = 1.0;   // Overall reverb level; also /reverb <0-1> over OSC
~reverbT60  = 4;    // Decay time, seconds
~reverbSize = 2;    // Room size (0.5-5)
~reverbDamp = 0.3;  // 0 = bright tail, 1 = dark
// ========== END TUNING ==========

s.options.sampleRate = 48000;
s.options.numOutputBusChannels = 2;
s.options.numInputBusChannels = 0;  // No input needed
s.options.device = "hw:1";
s.options.blockSize = 256;
s.options.hardwareBufferSize = 512;  // Match JACK buffer (-p512 in ~/.jackdrc)
s.options.inDevice = "hw:1";
s.options.outDevice = "hw:1";


s.waitForBoot({

    // On a slow boot (e.g. at startup) sclang can log in to the server twice;
    // the boot then aborts before creating the default group and every synth
    // fails with "Group 1 not found". Rebuild the node tree to be sure.
    s.initTree;
    s.sync;

    // ---- LOAD LINES ----
    ~lines = ~sampleDirs.collect({ |dir|
        PathName(dir).files
            .select({ |f| ["wav", "aif", "aiff"].includesEqual(f.extension.toLower) })
            .sort({ |a, b| a.fileName < b.fileName })
            .collect({ |f| Buffer.readChannel(s, f.fullPath, channels: [0]) });
    });

    s.sync;

    ~lines.do({ |bufs, i|
        ("sampler % (sensor %): % lines".format(i, ~sensors[i], bufs.size)).postln;
    });

    // ========== SYNTH DEFINITIONS ==========

    // One spoken line; frees itself at the end of the file or after release.
    // Plays dry to out and sends `send` of itself to the reverb bus `fx`.
    SynthDef(\line, { |bufnum, amp=0.8, gate=1, out=0, fx=0, send=0, atk=0.01, rel=0.3|
        var src = PlayBuf.ar(1, bufnum, BufRateScale.kr(bufnum), doneAction: 2);
        var eg = EnvGen.kr(Env.asr(atk, 1.0, rel), gate, doneAction: 2);
        var sig = (src * eg * amp) ! 2;
        Out.ar(out, sig);
        Out.ar(fx, sig * send);
    }).add;

    // Wind: filtered noise whose pitch, brightness and level drift slowly,
    // with a quieter resonant whistle on top. Each channel drifts on its own.
    SynthDef(\wind, { |out=0, amp=0.15, gust=0.6, lo=250, hi=1200|
        var sig = Array.fill(2, {
            var g = LFNoise2.kr(LFNoise1.kr(0.05).range(0.08, 0.3)).range(1 - gust, 1);
            // Pitch: a slow drift whose own speed wanders, a smaller flutter on top
            // (also at a wandering speed), and a pull upward when a gust builds
            var drift = LFNoise2.kr(LFNoise1.kr(0.07).exprange(0.08, 0.32)).range(0, 1);
            var flutter = LFNoise1.kr(LFNoise1.kr(0.13).exprange(0.4, 2)).range(0, 1);
            var pos = ((drift * 0.75) + (flutter * 0.1) + (g.linlin(1 - gust, 1, 0, 1) * 0.15)).clip(0, 1);
            var freq = pos.linexp(0, 1, lo, hi).lag(0.1);
            var noise = PinkNoise.ar;
            var body = BPF.ar(noise, freq, 0.6) * g;
            var whistle = BPF.ar(noise, freq * LFNoise2.kr(0.1).range(1.8, 2.6), 0.08) * 0.5 * g.squared;
            body + whistle
        });
        Out.ar(out, LPF.ar(sig, 5000) * amp.lag(2));
    }).add;

    // Piano note; frees itself once the note has decayed to silence.
    // Plays dry to out and sends `send` of itself to the reverb bus `fx`.
    SynthDef(\piano, { |out=0, fx=0, send=0, freq=440, gate=1, vel=60, amp=0.25, decay=0.8, release=0.8, hard=0.4, muffle=0.8|
        var sig = MdaPiano.ar(freq, gate, vel, decay, release, hard, muffle: muffle, stereo: 0.3) * amp;
        DetectSilence.ar(sig, 0.0001, doneAction: 2);
        Out.ar(out, sig);
        Out.ar(fx, sig * send);
    }).add;

    // Reverb: 100% wet — the sources supply their own dry signal
    SynthDef(\reverb, { |in, out=0, amp=1, t60=4, size=2, damp=0.3|
        var wet = JPverb.ar(In.ar(in, 2), t60, damp, size);
        Out.ar(out, wet * amp.lag(0.1));
    }).add;

    // Master volume, then a limiter so the louder mix can't clip the amp
    SynthDef(\masterVol, { |out=0, vol=0.25|
        ReplaceOut.ar(out, Limiter.ar(In.ar(out, 2) * vol.lag(0.1), 0.95, 0.01));
    }).add;

    s.sync;

    ~masterVolSynth = Synth(\masterVol, [\out, 0, \vol, ~totalVol], addAction: \addToTail);

    ~windSynth = Synth.before(~masterVolSynth, \wind, [
        \amp, ~windAmp,
        \gust, ~windGust,
        \lo, ~windLo,
        \hi, ~windHi
    ]);

    // Melody, bass and voices send into ~fxBus; the reverb reads it after them
    // and before masterVol. Piano notes are added at the head and voices just
    // before the reverb, so every send is written before the reverb reads it.
    ~fxBus = Bus.audio(s, 2);
    ~reverbSynth = Synth.before(~masterVolSynth, \reverb, [
        \in, ~fxBus,
        \amp, ~reverbReturn,
        \t60, ~reverbT60,
        \size, ~reverbSize,
        \damp, ~reverbDamp
    ]);

    // ========== BASS ==========
    // Called once per melody note; every 3-5 notes it releases the held bass
    // note and starts a new one on a different step of I / IV / V.
    ~bassNode = nil;
    ~bassLast = nil;
    ~bassLeft = 0;

    ~bassStep = {
        ~bassLeft = ~bassLeft - 1;
        if (~bassLeft <= 0) {
            var step = ~bassSteps.reject({ |n| n == ~bassLast }).choose;
            ~bassLast = step;
            ~bassLeft = rrand(~bassEvery[0], ~bassEvery[1]);

            // Same latency as the pattern, so the bass lands with the melody note
            s.makeBundle(s.latency, {
                if (~bassNode.notNil and: { ~bassNode.isPlaying }) { ~bassNode.set(\gate, 0) };
                ~bassNode = Synth(\piano, [
                    \fx, ~fxBus,
                    \send, ~bassSend,
                    \freq, (~bassRoot + step).midicps,
                    \vel, 60,
                    \amp, ~bassAmp,
                    \decay, 1.0,
                    \release, 0.8
                ]).register;
            });
        };
    };

    // ========== PIANO SEQUENCE ==========
    // Replace this Pdef with your generative sequence. Any \piano args can be
    // patterned: \freq / \degree / \note, \vel (1-127), \dur, \legato, \decay, \muffle.
    // Keep \fx and \send — they feed the reverb.
    // Keep the .collect at the end — it's what moves the bass every 3-5 notes.
    Pdef(\melody, Pbind(
        \instrument, \piano,
        \fx, ~fxBus,
        \send, Pfunc({ ~melodySend }),
        \scale, Pfunc({ ~curScale }),
        \octave, 4,
        \degree, Pwhite(0, 7),
        \dur, Pwhite(0.3, 3.0),
        \legato, 1.5,
        \vel, Pwhite(60, 80),
        \amp, Pfunc({ ~pianoAmp })
    ).collect({ |ev| ~bassStep.value; ev })).play;

    // ========== SAMPLER STATE ==========
    ~pressed   = [false, false];
    ~task      = [nil, nil];   // Routine stepping through the lines
    ~node      = [nil, nil];   // Line currently sounding
    ~lastStart = [nil, nil];   // Avoid starting on the same line twice running

    ~stop = { |i|
        if (~task[i].notNil) { ~task[i].stop; ~task[i] = nil };
        if (~node[i].notNil and: { ~node[i].isPlaying }) { ~node[i].set(\gate, 0) };
        ~node[i] = nil;
    };

    ~start = { |i|
        var bufs = ~lines[i];
        var idx;

        if (bufs.size > 0) {
            ~stop.(i);

            idx = (0..bufs.size - 1).reject({ |n| n == ~lastStart[i] }).choose ? 0;
            ~lastStart[i] = idx;

            ~task[i] = Routine({
                loop {
                    var buf = bufs[idx];
                    ~node[i] = Synth.before(~reverbSynth, \line, [
                        \bufnum, buf.bufnum,
                        \fx, ~fxBus,
                        \send, ~voiceSend,
                        \amp, ~amp[i],
                        \atk, ~atk,
                        \rel, ~rel
                    ]).register;
                    (buf.duration + ~lineGap).wait;
                    idx = (idx + 1) % bufs.size;
                };
            }).play(SystemClock);
        };
    };

    // ========== OSC HANDLERS ==========
    ~sensors.do({ |elec, i|
        OSCdef(("rhyme" ++ i).asSymbol, { |msg|
            var v = (msg.size > 1 and: { msg[1].isNumber }).if({ msg[1].asFloat }, { 0.0 });

            if (~pressed[i].not and: { v > ~onThresh }) {
                ~pressed[i] = true;
                if (~exclusive) { ~sensors.size.do({ |j| if (j != i) { ~stop.(j) } }) };
                ~start.(i);
            };

            if (~pressed[i] and: { v < ~offThresh }) {
                ~pressed[i] = false;
                ~stop.(i);
            };

            // Major while any sensor is held; back to minor once all are released
            ~curScale = if (~pressed.includes(true)) { ~scalePressed } { ~scaleRest };
        }, ("/touch" ++ elec).asSymbol, recvPort: NetAddr.langPort);
    });

    // If the audio server dies (e.g. JACK crashes), sclang would otherwise keep
    // running silently and systemd would never notice. Check every 5 s and
    // exit after two misses, so the communion-sc service restarts everything.
    ~serverWatch = Routine({
        var misses = 0;
        loop {
            5.wait;
            if (s.serverRunning) { misses = 0 } { misses = misses + 1 };
            if (misses >= 2) {
                "Audio server gone — exiting so systemd restarts communion-sc".postln;
                1.exit;
            };
        };
    }).play(SystemClock);

    // OSC listener so Python can set master volume at runtime
    OSCdef(\masterVolHandler, { |msg|
        var vol = msg[1].clip(0.0, 1.0);
        ~totalVol = vol;
        ~masterVolSynth.set(\vol, vol);
        ("masterVol set to: " ++ vol).postln;
    }, '/masterVol');

    // Reverb return level while running (send to this Pi, port 57120)
    OSCdef(\reverbHandler, { |msg|
        ~reverbReturn = msg[1].clip(0.0, 1.0);
        ~reverbSynth.set(\amp, ~reverbReturn);
        ("reverb return: " ++ ~reverbReturn).postln;
    }, '/reverb');

    ("✓ Ready! Listening on /touch" ++ ~sensors[0] ++ " and /touch" ++ ~sensors[1]).postln;
});
)
