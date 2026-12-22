#!/bin/bash
# Inputs stay on the local Mac. The user provides the original APK.
set -euo pipefail
cd -- "$(dirname "$0")"
umask 077
if [[ "$(uname -sm)" != "Darwin arm64" ]]; then echo "Requires Apple Silicon macOS."; exit 1; fi
mkdir -p work/{audio,pixel} logs
if [[ ! -d work/sdk ]]; then
    : "${WF2_SDK:?Set WF2_SDK to the dedicated Android SDK directory.}"
    ln -s "$(cd "$WF2_SDK" && pwd)" work/sdk
fi
for required in emulator/emulator emulator/lib/emulator_controller.proto platform-tools/adb system-images/android-16/default/armeabi-v7a/system.img; do
    [[ -f "work/sdk/$required" ]] || { echo "Missing SDK component: $required"; exit 1; }
done
/usr/bin/python3 -B prepare.py "$@"
/usr/bin/clang -O2 -Wall -Wextra audio/player.c -framework AudioToolbox -o work/audio/WF2Sound
work/audio/WF2Sound work/audio/game.pcm --test
bash sharp/build.sh
bash hd/build.sh --check
(cd work/hd && ./probe)
echo 'Build complete. Open Play.command to play.'
