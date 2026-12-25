#!/bin/sh
# Builds Vela for Linux. Needs Qt 6 (Quick, Shader Tools), libmpv, CMake, Ninja, and Swift in build/linux/swift of the main folder.
set -e
here=$(cd "$(dirname "$0")" && pwd)
main=$(dirname "$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)")
out=${VELA_BUILD:-$main/build/linux}
cmake -S "$here" -B "$out/app" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_Swift_COMPILER="${SWIFTC:-$out/swift/usr/bin/swiftc}" -DVELA_APPLE="$out/apple" -DVELA_SERVER="$out/server.conf" >/dev/null
cmake --build "$out/app"
