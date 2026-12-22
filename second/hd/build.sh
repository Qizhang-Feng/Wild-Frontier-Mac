#!/bin/bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
src="$PWD/hd"
mkdir -p work/hd
if [[ ! -f work/pixel/bridge.py || ! -d work/pixel/packages ]]; then
    bash sharp/build.sh
fi
/usr/bin/python3 -B hd/index.py
cd work/hd
/usr/bin/clang++ -std=c++17 -O3 "$src/Bake.cpp" -o bake
./bake
cp "$src/Pixel.metal" .
/usr/bin/clang++ -std=c++17 -O3 -c "$src/Enhance.mm" -o Enhance.o
compile_hd() {
    /usr/bin/swiftc -O -module-cache-path ../pixel/modules -import-objc-header "$src/Enhance.h" \
        "$src/MetalView.swift" Enhance.o -lc++ -framework CoreText -framework CoreGraphics "$@"
}
compile_hd "$src/main.swift" -o WF2HD
if [[ "${1:-}" == "--check" ]]; then
    compile_hd -D CHECK "$src/Review.swift" -o CheckHD
    /usr/bin/clang++ -std=c++17 -O3 "$src/Probe.mm" Enhance.o -framework ImageIO -framework CoreGraphics -framework CoreText -framework Foundation -o probe
fi
