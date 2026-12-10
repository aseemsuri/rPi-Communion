# AS-CAN1 — Communion Audio Node (Kochi)

Standalone audio node: an MPR121 touch board drives SuperCollider on the Pi,
playing `supercollider/spoken_rhyme.scd` (two spoken-word samplers, wind bed,
generative piano + bass, JPverb) through a MAX98357A I2S amp into a Dayton
transducer.

Branch `as-can1-max` = this amp build. Branch `as-can1-kochi` = the earlier
InnoMaker DAC HAT build (line out to an external amp).

This folder holds copies of the system files that live outside the repo, so the
node can be rebuilt from this branch. They are records — copy them into place,
the repo does not install them.

## Hardware

- Raspberry Pi Zero 2 W, hostname `AS-CAN1`, user `pi`
- MAX98357A I2S amp breakout (3 W mono, 4 Ω) → Dayton exciter (4 Ω / 5 W).
  Wired with cut female jumpers, soldered at the amp end:

  | Amp pad | Pi physical pin |
  |---|---|
  | 2.5–5V | 4 (5 V) |
  | GND | 6 |
  | BCLK | 12 (GPIO18) |
  | LRCLK | 35 (GPIO19) |
  | DIN | 40 (GPIO21) |
  | GAIN | unconnected = 9 dB (GND 12 dB, 100 kΩ→GND 15 dB, VIN 6 dB) |
  | SD | unconnected = (L+R)/2 mono |

  Speaker + (red) → the transducer's red-marked tab. Never ground a speaker output.
  No mixer control on this card — volume is `/masterVol` in SuperCollider.
- MPR121 on I2C 0x5a, powered from header pin 2 (5 V; the breakout has its own
  regulator — on pin 1 / 3.3 V it kept dropping off the bus)
- Electrodes in use: 3 and 9

## Rebuild

1. Flash Raspberry Pi OS Lite 64-bit (Trixie). In Imager: hostname `AS-CAN1`,
   user `pi`, SSH key, Wi-Fi, country IN.
2. `git clone -b as-can1-max https://github.com/aseemsuri/rPi-Communion.git ~/communion-project`
3. `cd ~/communion-project && ./setup_new_pi.sh`
   (it may stop at the volume step — card 3 is the old USB interface; ignore,
   the amp is set up below)
4. Amp — add to the end of `/boot/firmware/config.txt` and set onboard audio off
   (full file: `config.txt`):
   ```
   dtparam=audio=off
   dtoverlay=max98357a
   ```
   The card appears as `MAX98357A`.
5. JACK — `cp deploy/as-can1/jackdrc ~/.jackdrc`
   (`-dhw:MAX98357A`, 512-frame buffer; matches `hardwareBufferSize` in the script)
6. Piano + reverb — `sudo apt install sc3-plugins`, then
   `mkdir -p ~/.config/SuperCollider && cp deploy/as-can1/sclang_conf.yaml ~/.config/SuperCollider/`
   — compiles only MdaUGens and DEINDUGens. Loading all of sc3-plugins pushed the
   Pi into swap and crashed JACK.
7. Sensors — `cp configs/as-can1.json python/sensor_config.json`
   (set `osc.mac_ip` to the Mac's address — its Tailscale IP works anywhere)
8. Samples — copy into `supercollider/samples/rhymeA/` and `rhymeB/`
   (mono or stereo WAV, played in filename order; not in git — `.wav` is ignored).
   Backup: Dropbox `STUDIO/RPi-Audio-Nodes/AS-CAN1-samples/`.
9. Services — `bash systemd/setup-services.sh`, then the spoken-rhyme override:
   ```
   sudo mkdir -p /etc/systemd/system/communion-sc.service.d
   sudo cp deploy/as-can1/communion-sc.spoken-rhyme.conf /etc/systemd/system/communion-sc.service.d/spoken-rhyme.conf
   sudo systemctl daemon-reload
   ```
10. Remote access — `curl -fsSL https://tailscale.com/install.sh | sh`, then
    `sudo tailscale up --hostname=as-can1` and open the printed link.
    Reach it as `ssh pi@as-can1` from any machine on the tailnet.

## Running it

Quick controls (from `~/communion-project`):
```
./rhyme.sh [vol] [touch]   # (re)start the piece at vol (default 0.3); touch = also run Python
./rhyme.sh vol 0.8         # volume while running
./rhyme.sh stop | log
./tone.sh [vol] [Hz]       # test tone straight to the amp (stop the piece first)
```

Services directly:
```
sudo systemctl restart communion-sc        # after editing spoken_rhyme.scd
sudo systemctl restart communion-python    # after editing sensor_config.json
journalctl -u communion-sc -f
journalctl -u communion-python -f
```
Don't run `restart_sc.sh` / `run_python.sh` while the services are up — stop the
service first.

OSC in: SuperCollider on 57120 (`/reverb <0-1>`, `/masterVol`), Python on 57121
(`/recalibrate`, `/getconfig`, ...). OSC out to the Mac: `/can1/touchN`,
`/can1/mprrawN`, `/can1/gateN`.

## Networks

Saved Wi-Fi: `Fibre` (priority 10, has internet) and `zykrnet` (Mango, priority 0,
no internet). To prefer zykrnet: `sudo nmcli con modify zykrnet connection.autoconnect-priority 20`
and reboot. Tailscale needs internet, so it does not work on zykrnet alone.

## Auto-recovery

- Both services: `Restart=always`, 10 s.
- Python retries I2C reads and re-initialises the MPR121 itself; if that fails
  it exits and systemd restarts it. A hard-locked MPR121 still needs a power cut.
- SuperCollider exits when the audio server dies (JACK crash), so the service
  restarts the whole chain.
- Hardware watchdog — `sudo mkdir -p /etc/systemd/system.conf.d && sudo cp deploy/as-can1/watchdog.conf /etc/systemd/system.conf.d/ && sudo systemctl daemon-reexec`:
  reboots the Pi if the system hangs for 15 s.
