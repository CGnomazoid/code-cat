#!/bin/bash
# Build in isolation with the compiler pinned by whisper.blood's workspace.
set -euo pipefail
contents=$1
cache="$HOME/Library/Caches/Code Cat/whisper.blood"
mkdir -p "$cache" "$contents/Helpers"
stage=$(mktemp -d "$cache/build.XXXXXX")
trap 'rm -rf "$stage"' EXIT

unpack() {
    local name=$1 url=$2 hash=$3 strip=$4 archive="$cache/$3.tar.gz"
    if ! (cd "$cache" && echo "$hash  $hash.tar.gz" | shasum -a 256 -c - >/dev/null 2>&1); then
        curl -fsSL --retry 3 -o "$stage/download" "$url"
        (cd "$stage" && echo "$hash  download" | shasum -a 256 -c -)
        mv "$stage/download" "$archive"
    fi
    mkdir "$stage/$name"
    tar -xzf "$archive" -C "$stage/$name" --strip-components="$strip"
}

unpack compiler https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-macos-arm64.tar.gz \
    c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4 0
unpack engine https://codeload.github.com/Heman10x-NGU/whisper.blood/tar.gz/504c2b633eeab9fbd8d55aac74b3d63343b93179 \
    9c0f552c1e6f91bdce660a061f430ca898ca89f7b64f2fd540881c6189aa45f0 1

(
    cd "$stage/engine"
    BLOOD_TOOLCHAIN=local BLOOD_TOOLCHAIN_AUTO=0 BLOOD_CALLS=off \
        "$stage/compiler/blood" build wb.main --release -o whisper_blood
)
install -m 755 "$stage/engine/whisper_blood" "$contents/Helpers/whisper_blood"
cat "$stage/engine/LICENSE" "$stage/engine/THIRD_PARTY.md" > "$contents/Resources/whisper.blood-licenses.txt"
