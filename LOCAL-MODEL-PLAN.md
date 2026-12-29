# Plan: a small Qwen model for "Talk to Aster"

Status: plan only. Nothing here is built yet. Today "Talk to Aster" uses Apple's built-in model
(Foundation Models) with the free lookups in `Sources/Lookups.swift`.

## Why

Apple's model is free, private and already on the Mac, but it only runs on Apple silicon with
Apple Intelligence turned on, it only holds about 4,000 tokens, and it's fairly weak at facts.
A small open model gives people without Apple Intelligence a way to talk to her, and gives
everyone a somewhat smarter option that still runs offline.

## Where it lives

Settings > Advanced, as an opt-in: **"Smarter offline brain (downloads about 1 GB)"**.

- Off by default. Nothing is downloaded until they switch it on and press Download.
- It needs no macOS permission, so it doesn't break the "works with no permissions" rule.
- Shows the size before downloading, a progress bar while it downloads, and a Remove button
  that deletes the files.
- Files go in `~/Library/Application Support/Code Cat/Models/`.
- Once it's there, "Talk to Aster" uses it when Apple Intelligence isn't available, and a
  picker lets people choose which one she uses when both are.

## Which model

Pick the newest small Qwen instruct model at build time. Today that's the Qwen3.5 family
(Apache 2.0, so it can ship in a paid app):

| Model | 4-bit size | Fit |
| --- | --- | --- |
| Qwen3.5 0.8B | about 0.6 GB | Any Apple silicon Mac, 8 GB RAM. Chatty but weak. |
| Qwen3.5 2B | about 1.3 GB | Good default. 8 GB RAM is fine. |
| Qwen3.5 4B | about 3 GB | Noticeably better, wants 16 GB RAM. Offer as "bigger". |

Default: the 2B, with the 4B offered as a second choice on Macs with 16 GB or more.
Check tool calling on each before shipping; the model cards don't say. The mlx-community
conversions are tagged vision-language, which would also let her look at screenshots.

## How it runs

Two ways. Both end in the same place: an OpenAI-style chat endpoint on `localhost`, which
`Chat.askServer` in `Sources/Brain.swift` already streams from (that's how Ollama and
"Another server" work today).

1. **MLX (recommended long term).** Fastest on Apple silicon and lowest memory. The catch is
   the build: `mlx-swift` needs its Metal shaders compiled by Xcode, and `build.sh` uses plain
   `swiftc`. So build a tiny helper, `CodeCatBrain`, once with `xcodebuild` (mlx-swift +
   mlx-swift-examples' LLM library), sign it with the same Developer ID, and put it inside
   the app at `Contents/Helpers/`. Code Cat starts it on demand, on a random localhost port,
   and quits it after a few idle minutes so it frees its memory.
2. **llama.cpp's `llama-server` (quickest to try).** One prebuilt binary with Metal built in,
   GGUF model files, and an OpenAI-style server with tool calls (`--jinja`). Same start/stop
   story. Good for a first test; MLX is lighter on memory for the same model.

Either way the helper only listens on 127.0.0.1, so it needs no network permission.

## Lookups: the same five tools

`Lookups.swift` keeps the lookups separate from Apple's model on purpose:

- `Lookups.toolSpecs` is the five tools (webSearch, readPage, lookUp, news, macHelp) as
  OpenAI-style function definitions.
- `Lookups.run(name, args, log:)` runs one by name and returns the text for the model.

So `askServer` gains a small loop:

1. Send `messages` plus `"tools": Lookups.toolSpecs`.
2. If the reply has `tool_calls`, show "Searching…" in her bubble, run each with
   `Lookups.run`, append the results as `"role": "tool"` messages, and send again.
3. Stop after 4 rounds, or when the reply is plain text, and stream that into the bubble.

The same loop gives Ollama and "Another server" lookups too, for models that support tools.
The `LookupLog` already collects sources and the Apple Support button, so the buttons under
her answer work the same.

## Context and prompts

Small models drift. Keep the system prompt short (the same one Apple's model gets, from
`Chat.ask`), keep tool results capped (`Lookups.pageLimit`, `listLimit`), and keep only the
last few turns. Qwen's reasoning mode stays off by default; `Chat.withoutThinking` already
hides `<think>` blocks if it turns on.

## Open questions for Colin

- Which default size: 2B (smaller download) or 4B (smarter)?
- Download from Hugging Face directly, or mirror the files on the release page so a
  Hugging Face outage doesn't break it?
- Should the iPhone app ever get this? Probably not: Apple's model is there already and
  phone memory is tight.

## Later: Aster as a light computer-use helper

A first, small version is on the `aster-actions` branch (`Sources/Actions.swift`): read-only checks that need no
permission, and a short allow-list of actions behind Do things on your Mac in Settings > Advanced. They run right away, except shortcuts, which are asked first.
The rest of this section is still ideas.

Colin's idea: she helps people use their Mac, not just answers.

- **Point, don't click (no permissions).** For "where's the Wi-Fi setting", she walks to the
  spot on screen or opens the right place directly with a link
  (`x-apple.systempreferences:` panes, `open -b` for apps), then says what to press.
- **Hand-made tasks (no permissions, or one Automation prompt).** A short list of common jobs
  written by hand as Shortcuts or AppleScript: turn on Do Not Disturb, empty the Trash, show
  hidden files, change the wallpaper. The model only picks which one and fills in blanks; it
  never writes scripts.
- **Real clicking (opt-in in Settings > Advanced).** Needs Accessibility, so it's an Advanced
  switch with a plain warning, and every click is shown first and waits for a yes.
