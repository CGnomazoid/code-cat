#!/bin/bash
# Build the optional English dictation engine outside the signed app.
set -euo pipefail
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || {
    echo "whisper.blood requires an Apple Silicon Mac." >&2
    exit 1
}
export PATH="$HOME/.blood/bin:$PATH"
command -v blood >/dev/null || {
    echo "Install Blood 0.0.22 from https://github.com/anomalyco/blood/releases/tag/v0.0.22 first." >&2
    exit 1
}

dest="$HOME/Library/Application Support/Code Cat/whisper.blood"
mkdir -p "$dest"
stage=$(mktemp -d "$dest/.install.XXXXXX")
trap 'rm -rf "$stage"' EXIT
cd "$stage"
git init -q
git fetch --depth 1 https://github.com/Heman10x-NGU/whisper.blood.git 504c2b633eeab9fbd8d55aac74b3d63343b93179
git checkout -q --detach FETCH_HEAD
blood build wb.main --release -o whisper_blood
./whisper_blood selfcheck

model=ggml-base.en.bin
curl -fL --retry 3 -o "$model" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$model"
echo "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002  $model" | shasum -a 256 -c -
./whisper_blood info "$model"
mv "$model" "$dest/"
mv whisper_blood "$dest/"
echo "Installed in $dest. Choose whisper.blood in Code Cat's Advanced settings."
