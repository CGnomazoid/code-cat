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
# This revision omits a test fixture from its resources. SwiftPM checks
# test targets even when building just the library.
fixture='ASR/Parakeet/SlidingWindow/CTC/sample_medical.arpa'
for manifest in "$package/Package.swift" "$package/Package@swift-6.2.swift"; do
    if [[ -f "$package/Tests/FluidAudioTests/$fixture" ]] && ! grep -Fq "$fixture" "$manifest"; then
        sed -i '' '/\.copy("ASR\/Parakeet\/SlidingWindow\/Fixtures"),/a\
                    .copy("ASR/Parakeet/SlidingWindow/CTC/sample_medical.arpa"),
    ' "$manifest"
    fi
done
# The optional NeMo text normalizer links a second Rust runtime, conflicting
# with TinyASR. Kokoro's English phonemizer works without it.
nice -n 19 swift build --package-path "$package" --scratch-path "$package/.build-tts" --traits TTS \
    --target FluidAudio -j 4 -c release
cp -R "$package/.build-tts/release/FluidAudio_LuxTtsG2pResources.bundle" "$contents/Resources/"
cp "$package/LICENSE" "$contents/Resources/FluidAudio-LICENSE"
cp -R "$package/ThirdPartyLicenses" "$contents/Resources/FluidAudio-Licenses"
