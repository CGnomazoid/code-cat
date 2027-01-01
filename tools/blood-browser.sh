#!/bin/bash
# Fetch only at build time. Pin both files from the same upstream release.
set -euo pipefail
contents=$1
version=v0.1.14
release="https://github.com/context-dot-dev/blood-browser/releases/download/$version"
cache="$HOME/Library/Caches/Code Cat/BloodBrowser/$version"
mkdir -p "$cache" "$contents/Helpers"
temp=$(mktemp -d "$cache/build.XXXXXX")
trap 'rm -rf "$temp"' EXIT

fetch() {
    local name=$1 digest=$2
    if ! echo "$digest  $cache/$name" | shasum -a 256 -c - >/dev/null 2>&1; then
        curl --fail --silent --show-error --location --proto '=https' --retry 3 \
            "$release/$name" -o "$temp/$name"
        echo "$digest  $temp/$name" | shasum -a 256 -c - >/dev/null
        mv -f "$temp/$name" "$cache/$name"
    fi
}
fetch blood-browser-macos-arm64.gz 3b7034b0e16f6c9f7e8e8435f79a1896b282276b3d7fa11f0331a3e1addcfe70
fetch NOTICES.txt 2ef435368d05f715096a22e47b72403b9463c4f77eb0a943deffbf5bb77ee3f6
gzip -dc "$cache/blood-browser-macos-arm64.gz" > "$contents/Helpers/blood-browser"
chmod 755 "$contents/Helpers/blood-browser"
cp "$cache/NOTICES.txt" "$contents/Resources/Blood-Browser-NOTICES.txt"
