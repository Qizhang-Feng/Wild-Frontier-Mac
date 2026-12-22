#!/bin/bash
# Rebuild only the local Mac viewer. No interaction with the emulator data disk.
set -eu
cd -- "$(dirname "$0")/.."
src="$PWD/sharp"
mkdir -p work/pixel
cd work/pixel
if ! /usr/bin/python3 -I -B -c 'import sys;sys.path.insert(0,"packages");import grpc, grpc_tools.protoc,google.protobuf' 2>/dev/null; then
    /usr/bin/python3 -m pip install --target "$PWD/packages" grpcio==1.71.2 grpcio-tools==1.71.2 protobuf==5.29.6
fi
PYTHONPATH="$PWD/packages" /usr/bin/python3 -B -m grpc_tools.protoc \
    -I../sdk/emulator/lib -Ipackages/grpc_tools/_proto \
    --python_out=. --grpc_python_out=. ../sdk/emulator/lib/emulator_controller.proto
/usr/bin/swiftc -O -module-cache-path "$PWD/modules" "$src/Screen.swift" -o WF2Pixel
cp "$src/bridge.py" "$src/display.sb" .
