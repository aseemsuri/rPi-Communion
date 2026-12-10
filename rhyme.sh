#!/bin/bash
# Start / control the spoken_rhyme SuperCollider piece (wind, piano, bass, voices)
# through the communion-sc service.
#
#   ./rhyme.sh              start (or restart) at volume 0.3, touch script off
#   ./rhyme.sh 0.6          start at volume 0.6
#   ./rhyme.sh 0.6 touch    start and also run the touch (Python) script
#   ./rhyme.sh vol 0.8      change volume while it's running (0.0-1.0)
#   ./rhyme.sh stop         stop it
#   ./rhyme.sh log          follow its log (Ctrl-C to leave)

PY=~/mpr121-env/bin/python

setvol() {
    $PY -c "import sys;from pythonosc.udp_client import SimpleUDPClient as C;C('127.0.0.1',57120).send_message('/masterVol',float(sys.argv[1]))" "$1"
    echo "volume → $1"
}

case "$1" in
    stop)
        sudo systemctl stop communion-sc
        echo "stopped"
        ;;
    vol)
        setvol "${2:?usage: ./rhyme.sh vol 0.5}"
        ;;
    log)
        journalctl -u communion-sc -f
        ;;
    *)
        VOL=${1:-0.3}
        pkill -f "aplay -q -D plughw" 2>/dev/null   # stop tone.sh if it's holding the card
        pkill speaker-test 2>/dev/null
        START=$(date "+%Y-%m-%d %H:%M:%S")
        sudo systemctl restart communion-sc
        # communion-sc pulls in the touch script; stop it unless asked for
        [ "$2" = "touch" ] || sudo systemctl stop communion-python
        echo -n "starting"
        for i in $(seq 1 60); do
            if journalctl -u communion-sc --since "$START" --no-pager | grep -q "Ready!"; then
                echo " — ready"
                setvol "$VOL"
                exit 0
            fi
            echo -n "."; sleep 1
        done
        echo " — not ready after 60 s; check ./rhyme.sh log"
        exit 1
        ;;
esac
