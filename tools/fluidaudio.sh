#!/bin/bash
set -euo pipefail
package=$1
contents=$2
revision=${package##*/}
if [[ ! -d "$package/.git" ]]; then
    mkdir -p "$package"
    git init -q "$package"
fi
if [[ "$(git -C "$package" rev-parse --verify HEAD 2>/dev/null || true)" != "$revision" ]]; then
    git -C "$package" fetch -q --depth 1 https://github.com/FluidInference/FluidAudio.git "$revision"
    git -C "$package" checkout -q --detach "$revision"
fi
# The optional NeMo text normalizer links a second Rust runtime, conflicting
# with TinyASR. Kokoro's English phonemizer works without it.
nice -n 19 swift build --package-path "$package" --scratch-path "$package/.build-tts" --traits TTS \
    --target FluidAudio -j 4 -c release
cp -R "$package/.build-tts/release/FluidAudio_LuxTtsG2pResources.bundle" "$contents/Resources/"
cp "$package/LICENSE" "$contents/Resources/FluidAudio-LICENSE"
cp -R "$package/ThirdPartyLicenses" "$contents/Resources/FluidAudio-Licenses"
