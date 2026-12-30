#!/bin/bash
# Build the dependency-free TinyASR static library. Keep Rust private to this
# build cache. Only the linked code and license notices ship in Code Cat;
# TinyASR's speech models are downloaded on demand from Settings.
set -euo pipefail
contents=$1
src=$2
if [[ "$(uname -m)" != "arm64" ]]; then
    echo "TinyASR currently builds for Apple Silicon (arm64) only." >&2
    exit 1
fi
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
cache="$HOME/Library/Caches/Code Cat/TinyASR/$revision"
mkdir -p "$cache"
stage=$(mktemp -d "$cache/build.XXXXXX")
trap 'rm -rf "$stage"' EXIT

fetch() {
    local url=$1 hash=$2 file="$cache/$3"
    mkdir -p "$(dirname "$file")"
    if [[ ! -f "$file" ]] || ! echo "$hash  $file" | shasum -a 256 -c - >/dev/null; then
        curl -fsSL --retry 3 -o "$stage/download" "$url"
        echo "$hash  $stage/download" | shasum -a 256 -c - >/dev/null
        mv "$stage/download" "$file"
    fi
}
while read -r hash file; do
    fetch "https://raw.githubusercontent.com/dkaraush/tinyasr/$revision/$file" "$hash" "$file"
done < tools/tinyasr/tinyasr.sha256

lib="$cache/libtinyasr-1.101.0.a"
if [[ ! -s "$lib" ]]; then
    # Extract just the compiler and standard library without running installers.
    for component in rustc rust-std; do
        case "$component" in
            rustc) hash=363255fc6383e76914f449499d3262fffa7cedbd1f3141f43a042656372ed1f4 ;;
            rust-std) hash=7122678529507c84881fe191fa2be6d28014b9cbf73723853d161680bffe2b0d ;;
        esac
        name="$component-1.101.0-aarch64-apple-darwin.tar.xz"
        fetch "https://static.rust-lang.org/dist/2026-12-24/$name" "$hash" "$name"
        tar -xf "$cache/$name" -C "$stage" --strip-components=2
    done
    "$stage/bin/rustc" --edition 2024 --crate-name tinyasr --crate-type staticlib \
        -C opt-level=3 -C panic=abort --cfg 'feature="std"' --cfg 'feature="c-api"' \
        "$cache/src/lib.rs" -o "$stage/libtinyasr.a"
    mv "$stage/libtinyasr.a" "$lib"
fi
cp "$lib" "$src/libtinyasr.a"
cp "$cache/include/tinyasr.h" "$src/"
{
    echo 'TinyASR by Telegram (https://github.com/dkaraush/tinyasr)'
    cat "$cache/LICENSE" tools/tinyasr/Silero-LICENSE
} > "$contents/Resources/TinyASR-licenses.txt"
