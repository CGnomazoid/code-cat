#!/bin/bash
# Embed the upstream universal macOS framework (Metal on Apple Silicon).
set -euo pipefail
contents=$1
cache="$HOME/Library/Caches/Code Cat"
mkdir -p "$cache" "$contents/Frameworks"
stage=$(mktemp -d "$cache/transcribe.XXXXXX")
trap 'rm -rf "$stage"' EXIT
archive="$cache/TranscribeCpp-0.6.0.zip"
hash=f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd
verify() { echo "$hash  $1" | shasum -a 256 -c - >/dev/null; }
if [[ ! -f "$archive" ]] || ! verify "$archive"; then
    curl -fsSL --retry 3 -o "$stage/download" \
        https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip
    verify "$stage/download"
    mv "$stage/download" "$archive"
fi
ditto -x -k "$archive" "$stage"
framework="$stage/TranscribeCpp.xcframework"
ditto "$framework/macos-arm64_x86_64/CTranscribe.framework" "$contents/Frameworks/CTranscribe.framework"
cat "$framework"/LICENSE* > "$contents/Resources/transcribe-licenses.txt"
