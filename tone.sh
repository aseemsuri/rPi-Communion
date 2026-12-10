#!/bin/bash
# Test tone straight to the audio card, bypassing SuperCollider.
# Usage: ./tone.sh [volume 0.0-1.0] [frequency Hz, whole number] [card]
#   ./tone.sh            -> 0.3, 440 Hz, MAX98357A
#   ./tone.sh 0.5 200
# Ctrl-C to stop. If the card is busy: sudo systemctl stop communion-sc
VOL=${1:-0.3}
FREQ=${2:-440}
CARD=${3:-MAX98357A}
python3 -c "import math,array,sys;a=float(sys.argv[1]);f=float(sys.argv[2]);b=array.array('h',[int(a*32767*math.sin(2*math.pi*f*n/48000)) for n in range(48000)]).tobytes();[sys.stdout.buffer.write(b) for _ in iter(int,1)]" "$VOL" "$FREQ" \
  | aplay -q -D "plughw:$CARD" -f S16_LE -r 48000 -c 1
