# Code Cat

A pet that lives on your Mac, purrs when you pet it, and it's friends with all your favorite chatbots!

**[Download for Mac](https://github.com/CGnomazoid/code-cat/releases/latest/download/Code.Cat.dmg)** · [Website](https://cgnomazoid.github.io/code-cat/) · [Buy her treats](https://buymeacoffee.com/code_cat)

![Six desktop pets sitting in a row and waving: Astra the tabby kitten, Maple the fox, Sprocket the robot, Pinch the crab, Mochi the axolotl and Pip the duckling](docs/readme/pets.gif)

Your pet sits on your screen while you work. Hover over it to type or talk to Claude, ChatGPT, Siri and others. Pick Astra, one of her five friends, or make your own from a photo.

Free, open source, and **needs no permissions to get started**. It's an unofficial fan project, not affiliated with Anthropic, OpenAI or Apple.

## Install

Needs a Mac with an Apple chip (M1 or later) on macOS 26 or later.

1. [Download Code Cat](https://github.com/CGnomazoid/code-cat/releases/latest/download/Code.Cat.dmg). It's always the newest version.
2. Open **Code Cat.dmg** and drag **Code Cat** onto **Applications**.
3. Open Code Cat from your Applications folder.

Code Cat is signed and notarized by Apple, so it opens like any other app you download. The first time, your Mac asks whether you want to open an app from the internet; click **Open**.

<details>
<summary>If your Mac blocks it</summary>

That only happens with a copy that wasn't notarized, like a release from before December 2026. Click **Done** (not Move to Trash), then open **System Settings › Privacy & Security**, scroll to **Security** and click **Open Anyway** next to Code Cat. If the button isn't there, open Code Cat again first.

</details>

To talk to Claude you need the free [Claude app](https://claude.ai/download).

## Meet your pet

A short guide opens the first time. Pick a pet and give it a name, choose who it talks to, then pick a size and whether it should move out of the way of your windows. That's it: your pet runs to the corner of your screen and settles in.

![Astra being petted, bobbing to music, jumping when Claude Code finishes, and watching a phone during a call](docs/readme/tricks.gif)

- **Pet her.** Click her, then rub her head, cheeks, chin or back.
- **Ask something.** Hover over her and type in her box. Return asks her; the Claude or ChatGPT button on the left sends the same words there instead. The mic dictates and the camera adds a screenshot. Press Tab, or right-click the button, to switch assistants.
- **Play.** Right-click her and open **Play With Me** for yarn or a treat.
- **Music.** She bobs along to Apple Music, Spotify and other music apps.
- **Calls.** A little phone shows up beside her while you're on a call.
- **Thoughts.** Now and then a little thought pops up. Right-click and pick **Any Thoughts?** for one now.
- **Leave her be.** She looks around, licks her paw, yawns, and curls up if you're away for a while. Click to wake her.

## She naps on your windows

![Astra trotting across a desktop, hopping onto a code editor window's title bar, and curling up to sleep](docs/readme/naps.gif)

When things are quiet she hops onto a window and curls up, and rides along when you drag it. Drag her over any window and hold for a moment to sit her there, or right-click and open **Where Should I Sit?** to pick an app for her. With **Move out of the way** on, she walks off anything she's covering. She hides when a video or an app goes full screen.

## No permissions to start

Floating, walking, napping, moving out of the way, thinking, screenshots and handing messages to Claude or ChatGPT all work with no permissions. A few extras are off in **Settings › Advanced** until you turn them on, and your Mac asks only then, only for that one.

<details>
<summary>The extras, and what happens without them</summary>

| In Settings › Advanced | What it adds | Your Mac asks about | Without it |
| --- | --- | --- | --- |
| **Paste and send for you** | Pastes your message and screenshot into Claude or ChatGPT and presses Return, starts voice there, and types into Siri. | Accessibility | A new chat opens with your message filled in. Press Return to send, and ⌘V to add a screenshot. |
| **Peek at the screen** | Drag out any part of the screen for a screenshot, and find empty spots inside windows. | Screen Recording | Pick a window or screen in your Mac's own picker. She only knows where windows are. |
| **Dictate in her text box** | Her own dictation, done on your Mac. | Microphone | The mic uses your Mac's Dictation. |
| **React to the music** | Bobs to the real beat of your music app. | System audio | She still bobs, just not to the real song. |
| **Browse along with you** | When you stay on a page for about 20 seconds, she browses that site on her phone, and watches a string toy on streaming sites. Safari, Chrome, Arc, Edge and Brave. | Automation, once per browser | She still watches along in the Apple TV app and other streaming apps. |
| **Read what's on screen** | Ask "where's Export?" and she runs over and points at it. She reads the front window to answer questions about it, and explains a window when you drop her on it (or right-click › **What's This?**). | Accessibility | With Peek at the screen on, she finds words by reading a screenshot instead. Otherwise she can't see into apps. |
| **Click and type for you** | She runs over and clicks buttons and menu items, types into the box you're in, presses shortcuts, arranges windows, and learns a task by watching you do it once (right-click › **Lessons**). She asks before anything that sends, deletes, buys or quits. | Accessibility | She points instead of clicking. |

**Browse along** takes a signed-out picture of the site's public homepage. Your tab's path, search terms and cookies stay out of the picture request. Code Cat includes [Blood Browser](https://github.com/context-dot-dev/blood-browser) and runs it with page scripts disabled. WebKit takes over if a capture fails or comes back blank.

If you take a permission away, its switch turns off and she goes back to the way without it. For Accessibility, a little card shows you what to click. Reading the screen and clicking for you need it for every app, and your Mac shows a red warning about that. Pasting and sending only needs it for your assistant, so there, click **Cancel** if you see the red page.

</details>

## Make her yours

**Your own pet.** Right-click and choose **Choose Pet › Make or Find Your Pet…**. Pick **Make your own pet** to have ChatGPT draw a pet from your photo (the guide fills in the prompt), or **Import it…** to bring a ChatGPT pet, `.codepet` file, sprite sheet, zip or folder. Astra herself started out as a photo of my cat:

![A photo of a real tabby kitten, an arrow, and the animated desktop pet based on her](docs/cat-to-pet.gif)

**Share.** **Choose Pet › Share** saves your pet as one `.codepet` file with just its picture, name and thoughts. Double-click one to add it.

**Assistants.** Claude (default), ChatGPT and Siri open in their own apps. Apple Intelligence, [Ollama](https://ollama.com) or any OpenAI-compatible server answer in a speech bubble. Change it from the right-click menu or **Settings › Assistant**; the Settings window takes on its colors.

**Talk to your pet.** Hover over her, type in her box and press Return, and she answers herself in her bubble, using Apple's built-in model (Apple silicon with Apple Intelligence on), whatever assistant is picked. When a question needs it, she looks things up for free, with no keys or accounts: a DuckDuckGo search, the top page read off screen in WebKit (muted, nothing kept), the Mac's Dictionary, Wikipedia, Wikipedia's Current events and Hacker News for news, and Apple Support for Mac how-tos, with a button to the source under her answer. Turn it off with **Look things up online** in **Settings › Assistant**. Check it with `"Code Cat.app/Contents/MacOS/CodeCat" --check-lookups "your question"`. She picks up where you left off; the speech bubble button, or right-click › **Talk to Astra…**, opens your last chat. The clock in her bubble has your past chats, and the plus starts a new one. You can also type `/new` or `/clear` for a new chat, or `/exit` to close it. The last 30 chats are kept only on your Mac, in `~/Library/Application Support/Code Cat/Chats.json`, until you delete them from the clock menu. She also remembers things about you from one chat to the next: say "remember that I'm vegetarian", "forget my sister's birthday" or "what do you remember about me?". She picks up lasting things you mention too, and shows each one with an **Undo**. **Settings › Memory** lists everything, to change, delete or turn off; it's kept in `~/Library/Application Support/Code Cat/Memories.json`. She can also check disk space, battery, memory, network address, uptime and busy apps, and with **Do things on your Mac** on in **Settings › Advanced** she can open apps, websites and parts of System Settings, show a folder, switch Dark or Light Mode, set the volume, play, pause and skip in Apple Music (a song, playlist or artist from your library, or a search in Music for anything else), and run one of your shortcuts by name (handy for Home scenes). Only shortcuts wait for you to press Do It; the rest just happen (`--check-actions` prints the checks and what each action would do, without doing any). A small offline Qwen model is planned: see [LOCAL-MODEL-PLAN.md](LOCAL-MODEL-PLAN.md).

**Let her use your Mac.** With **Read what's on screen** and **Click and type for you** on in **Settings › Advanced**, ask things like "click Export", "choose File › Duplicate", "type hello in the search box", "press command+s", "put Safari on the left half" or "what does this window say?". She runs over to what she'll press and lights it up (orange when she's about to ask), and does longer tasks one step at a time, with the step she's on in her bubble. She asks first before anything that sends, deletes, buys, submits or quits, and before Return in chat apps, browsers and Terminal. She never types in password boxes, stays out of password managers and permission windows, and won't change privacy or account settings. Press Escape or click her to stop; "undo that" takes back her last step where the app can. Everything happens on your Mac with Apple's model. Check it without clicking anything: `"Code Cat.app/Contents/MacOS/CodeCat" --check-hands "words to find"`, then switch to the app within three seconds.

**Teach her a task.** Right-click › **Lessons** › **Teach Me Something…**, do the task once, then click **Done** (or click her) and name it. She keeps what you clicked by its name (the Export button, File › Duplicate), so it still works when windows move. Ask her to do it by name, or pick it from **Lessons**. What you type is kept in the lesson, in `~/Library/Application Support/Code Cat/Lessons.json`, never from password boxes.

**Ask her to keep an eye on things.** "Tell me when this download finishes", "when the build is done", "when Xcode quits" or "when this page changes". She watches Downloads (your Mac asks once about that folder), the programs that build code, the app, or the page every 5 minutes, then hops and tells you. Right-click › **Watching** lists them, and stops them. No switch needed; watches end when Code Cat quits.

**iPhone.** With Claude as your assistant and a paid Claude plan, **Choose Pet › Put on Your iPhone…** makes a Home Screen widget of your pet that you can tap to pet.

**Coding agents.** She jumps when [Claude Code](https://code.claude.com/docs), Codex, OpenCode, Pi or Hermes finishes, droops when it fails, and waits for you when it needs an answer. Click her to jump to that session. **Settings › Coding Agents** has the steps.

<details>
<summary>Coding agent setup</summary>

Claude Code:

```bash
claude plugin marketplace add CGnomazoid/code-cat
claude plugin install code-cat@code-cat
```

Codex, OpenCode, Pi or Hermes (put the agent's name at the end):

```bash
curl -fsSL https://raw.githubusercontent.com/CGnomazoid/code-cat/main/agents/install.sh | sh -s codex
```

It only adds Code Cat's own files and lines, and running it twice won't add them twice. For Codex, type `/hooks` and trust them; for Pi, `/reload`. The scripts are in [`agents/`](agents). Codex has no hook for a failed turn, and Pi only shows needs-you when another extension asks something.

</details>

## Updates

About once a day she checks GitHub for a new version and tells you in a speech bubble; click **Update Now** and she's back in a few seconds, right where she was. You can turn on automatic updates or turn the check off in **Settings › Updates**. Your Mac may ask for any extras' permissions again after an update.

Her thoughts and answers come in bubbles you can color: **Settings > Pet > Bubbles** has presets, plain white, any color of your own, or a gradient between two.

To put her away for a while without quitting, right-click her and choose **Hide in Menu Bar**. She hops into the cat in your menu bar; click it and choose **Show** to bring her back.

To remove her, turn off **Open at login**, quit Code Cat, and drag it to the Trash.

## Privacy

There's no account and no server, and I don't collect anything. Messages go only to the assistant you pick. What your pet remembers about you is kept in one file on your Mac and used only by Apple's built-in model. It's never sent to Claude, ChatGPT, Ollama or a server, and its words are kept out of her web searches unless you've said them in that chat. Screenshots are taken only when you click the button. Thoughts are written ahead of time; she only knows the name of the app in front, never what's in it. The music, screen, browsing, reading and clicking extras stay on your Mac; only a page you ask her to watch is fetched, signed out. The daily update check is the only thing that reaches the internet on its own.

## Feedback and support

Found a bug or have an idea? Email code.cat.feedback@icloud.com, [open an issue](https://github.com/CGnomazoid/code-cat/issues/new), or use **Settings › Feedback** in the app.

If you'd like to chip in, you can [buy her some cat treats](https://buymeacoffee.com/code_cat). Tips help pay for the yearly Apple Developer account that keeps her signed and checked by Apple, and could put her on the App Store. Someday maybe an iPhone app, too.

---

## For developers

The app is written in Swift and bundles a local speech engine. You need a Mac with an Apple chip on macOS 26 or later, and Xcode or its command line tools.

```bash
git clone https://github.com/CGnomazoid/code-cat.git
cd code-cat
git checkout nightly        # where new work lands; main is the release
./make-dmg.sh               # builds, signs and packages Code Cat.dmg (./build.sh just builds the app)
```

### On-device dictation and voice mode

Build with `./build.sh`. In **Settings › Advanced**, enable **Dictate in her text box** and choose **Speech recognition**. **Apple Speech** is the default. Switching to **[TinyASR](https://github.com/dkaraush/tinyasr)** downloads its models once (~35 MB), verifies their SHA-256 checksums and saves them in `~/Library/Application Support/Code Cat/TinyASR/` (nothing extra is bundled inside the app).

| Engine | When text appears | Model download |
| --- | --- | --- |
| Apple Speech | Live, in your system language when supported | Managed by macOS |
| [TinyASR](https://github.com/dkaraush/tinyasr) | Live English with a second pass for corrections | 35 MB on demand |

Under the text box, tap the **mic** button to dictate (tap again to finish; typing, sending or closing cancels). Tap the **waveform** button next to it to start **Voice mode** with her, or right-click the assistant button to talk to your assistant out loud. Voice mode listens hands-free, auto-sends after a pause (using TinyASR's end-of-turn detection when active), speaks replies aloud for in-bubble assistants (Apple Intelligence, Ollama, Another server, or Talk to your pet), and keeps listening for your next turn. Audio stays in memory on this Mac. TinyASR's optional Vocabulary field helps with names and technical terms, and you can remove its downloaded model from Settings at any time.

Voice mode uses [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) through [FluidAudio](https://github.com/FluidInference/FluidAudio) for English replies. Each bundled pet has its own voice. Added pets get a consistent voice based on their sprite sheet path. The first voice session downloads the model and voice files from Hugging Face. While the model loads or if synthesis fails, Code Cat uses macOS speech. Once cached, speech runs locally. Building requires Swift 6.2 or later.

To compare the same English recording across both engines, run this from the checkout after building.

```bash
"Code Cat.app/Contents/MacOS/CodeCat" --compare-dictation /path/to/english.wav
```

Append `apple` or `tiny` to test only one engine. Each runs twice with no custom vocabulary. The command prints the transcript, time to first text and total milliseconds. It feeds the file as fast as possible. The second run helps separate model startup from processing time. Use the mic to judge live lag. The command leaves your selected engine unchanged.

The first Apple Silicon build builds TinyASR with a private, checksum-verified Rust toolchain cached under `~/Library/Caches/Code Cat/`. No system Rust installation is required.

### Releases

Work goes to `nightly`; merging into `main` builds, signs and publishes a release. Changes that only touch the website (`docs/`), docs or `tools/` don't make a release. Builds from anything but `main` get a Developer page in Settings with a reset button. To publish a release from your Mac instead, run `./release.sh`: it asks for the version, title and notes, builds a signed, notarized DMG from `main`, checks it and publishes it (needs `gh` signed in, the Developer ID certificate in your keychain and a notary profile; see [SIGNING.md](SIGNING.md)).

<details>
<summary>Signing</summary>

Releases are signed with a Developer ID certificate, use the hardened runtime, and are notarized by Apple, with the ticket stapled to both the app and the disk image. Your Mac remembers permissions by the certificate an app is signed with, so updates keep them.

Building it yourself needs no certificate: `build.sh` and `make-dmg.sh` sign ad hoc when your keychain has none, and the app works the same, though macOS asks for permissions again after each build. To keep them between your own builds, make a self-signed certificate named **Code Cat Signing** (Keychain Access › Certificate Assistant › Create a Certificate, Identity Type **Self Signed Root**, Certificate Type **Code Signing**). Set `CODECAT_SIGN_ID` to pick a certificate (or `-` for ad hoc). [SIGNING.md](SIGNING.md) covers the release setup: the certificate, notarization and the GitHub secrets.

</details>

<details>
<summary>How updates are checked</summary>

Before anything is replaced, she checks that the release and file came from this project on GitHub over HTTPS, that the file matches GitHub's SHA-256 fingerprint, and that what's inside is Code Cat, undamaged and newer. The new copy is built beside the old one and they swap in one step; if it doesn't start and report back within 30 seconds, they swap back. Releases are also signed with a Developer ID and notarized by Apple, and a signed copy only takes an update signed by the same developer, so taking over this GitHub account alone isn't enough to slip in a different app. Leave automatic updates off if you'd rather look first.

</details>

<details>
<summary>Pet sheet format</summary>

PNG or WebP, transparent background, 8 columns of 192 × 208 cells (1536 × 3952 for everything, 1536 × 2288 for the first 11 rows, 1536 × 2496 for those and the carried row, or 1536 × 1872 for the first 9). Rows: sitting and blinking (eyes closed in frame 3), run right, run left, wave, jump, sad, waiting, two fidgets, and optionally 16 gaze directions over two rows, clockwise from up. The full sheet adds four rows of head turns, then grooming, yawning, falling asleep, and hanging by the scruff for when you drag them (without the hand, which the app draws at x 96, y 90). Sheets without that last row use the jump instead. ChatGPT's 17-row sheets work too, as do other sizes with the same proportions from 768 to 8192 wide.

A `.codepet` is a zip holding `spritesheet.png` or `.webp` (or a `pet.json` with `spritesheetPath` and `displayName`). The five extra pets are drawn by [`tools/pets/make_pets.py`](tools/pets). The website lives in [`docs/`](docs), and the GIFs here come from [`tools/make-readme-gifs.py`](tools/make-readme-gifs.py).

</details>

<details>
<summary>Known limits</summary>

- Voice finds its button by its English name, so it won't work if Claude or ChatGPT is in another language, and an app update could break it or the paste.
- She also looks over when you open Notification Center yourself.
- Available dictation languages depend on the selected engine. Apple Intelligence reads screenshots only on macOS 27 or later.

</details>

## License

The code is [MIT](LICENSE). The art of Astra is [CC BY-NC 4.0](ART-LICENSE.md): share and change it with credit, but not to make money.
