#!/bin/sh
# Makes one of the two packages: `make.sh mine` (Apple's font and icons, for this laptop only) or `make.sh others`.
# Each goes into a folder of its own, build/linux/flatpak/<which>/updates, that Flatpak installs and updates from. Nothing goes online.
set -e
which=$1
case $which in mine|others) ;; *) echo "make.sh mine | others"; exit 1 ;; esac
here=$(cd "$(dirname "$0")" && pwd)
top=$(git -C "$here" rev-parse --show-toplevel)
main=$(dirname "$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)")/build/linux
out=$main/flatpak/$which
rm -rf "$out/source"
mkdir -p "$out/source/own"
# What is committed, so a package can always be made again.
git -C "$top" archive HEAD Linux Sources | tar -x -C "$out/source"
cp "$main/server.conf" "$out/source/own/server.conf"
if [ "$which" = mine ]; then cp -r "$main/apple" "$out/source/own/apple"; fi
sed "s|@SWIFT@|$main/swift|g" "$here/io.github.naturelvr.Vela.yaml" > "$out/io.github.naturelvr.Vela.yaml"
cd "$out"
flatpak run org.flatpak.Builder --user --force-clean --disable-rofiles-fuse --state-dir="$main/flatpak/state" \
    --default-branch="$which" --repo="$out/updates" "$out/build" io.github.naturelvr.Vela.yaml
flatpak build-update-repo --generate-static-deltas --prune "$out/updates"
