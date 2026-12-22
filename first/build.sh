#!/bin/bash
# Run on an Apple Silicon Mac. Source and generated packages stay in work/.
set -euo pipefail
cd -- "$(dirname "$0")"
unset GIT_DIR GIT_WORK_TREE
test "$(uname -sm)" = 'Darwin arm64' || { echo 'Requires an Apple Silicon Mac.' >&2; exit 1; }
pin=8eb3418b3343bc1e3d1a330b55cb1d708a015721
source_dir="$PWD/work/touchHLE"
mkdir -p work
python3 -B package.py --check
if [[ ! -d "$source_dir/.git" ]]; then
    git clone --branch v0.3.0 --depth 1 https://github.com/touchHLE/touchHLE.git "$source_dir"
fi
[[ "$(git -C "$source_dir" rev-parse HEAD)" == "$pin" ]] || { echo "Expected touchHLE $pin"; exit 1; }
if git -C "$source_dir" diff --quiet HEAD --; then
    git -C "$source_dir" apply "$PWD/WildFrontier-touchHLE.patch"
fi
git -C "$source_dir" diff --no-ext-diff --no-color --abbrev=7 --unified=3 HEAD -- | cmp - WildFrontier-touchHLE.patch || {
    echo 'Source differs from the expected patch. Existing files were kept.' >&2
    exit 1
}
git -C "$source_dir" submodule update --init --recursive
export MACOSX_DEPLOYMENT_TARGET=13.0
export CMAKE_POLICY_VERSION_MINIMUM=3.5
export CMAKE_BUILD_PARALLEL_LEVEL="${CMAKE_BUILD_PARALLEL_LEVEL:-6}"
export CARGO_NET_GIT_FETCH_WITH_CLI=true
(cd "$source_dir" && cargo build --release --locked --bin touchHLE)
python3 -B package.py
