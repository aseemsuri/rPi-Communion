#!/bin/bash

# Restart SuperCollider cleanly: stop sclang/scsynth/JACK, wait until they
# have fully exited (starting too early leaves the server without its default
# group — "Ready" but silent, with "Group 1 not found"), then run the script.
#
# Usage: ./restart_sc.sh                      # spoken_rhyme.scd
#        ./restart_sc.sh communion_sc_cl3.scd # any script in supercollider/

SCRIPT="${1:-spoken_rhyme.scd}"

pkill sclang
pkill scsynth
pkill jackd
while pgrep -x "sclang|scsynth|jackd" > /dev/null; do
    sleep 0.5
done

# Run SuperCollider in headless mode with Qt offscreen rendering.
# Unset DISPLAY so an `ssh -Y` session doesn't make Qt try the Mac's X server
# and its OpenGL ("fbconfig" / "visuals" errors); no GPU is needed.
unset DISPLAY
cd /home/pi/communion-project
QTWEBENGINE_CHROMIUM_FLAGS="--disable-gpu" QT_QPA_PLATFORM=offscreen QT_XCB_GL_INTEGRATION=none LIBGL_ALWAYS_SOFTWARE=1 sclang "supercollider/$SCRIPT"
