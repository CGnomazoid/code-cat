# Code Cat

A pet that lives on your Mac, purrs when you stroke it, and knows Claude.

![A photo of a real tabby kitten, an arrow, and the animated desktop pet based on her, looking around and being petted](docs/cat-to-pet.gif)

**This is just an example.** On the left is my real cat, Astra. On the right is the pet I made from her photo. She comes with the app so you have someone to start with, but **your Code Cat can be your own cat**, or any other pet you make in ChatGPT. [Here's how to add yours](#bring-your-own-pet).

Your pet sits on your screen while you work. Hover over it to type or talk to Claude.

Code Cat is free. It's an unofficial fan project, not affiliated with Anthropic, OpenAI or Apple.

## Install

You don't need Terminal or any technical know-how.

**Check your Mac first.** Click the Apple logo in the top left of your screen, then **About This Mac**. You need both of these:

- **Chip** starts with "Apple", such as Apple M1. If it says Intel, Code Cat won't run.
- **macOS** is 26 or higher. If it's lower, look for an update in **System Settings › General › Software Update**.

**Then install Code Cat:**

1. Go to the [Code Cat downloads page](https://github.com/CGnomazoid/code-cat/releases).
2. Under the newest version, click **Code Cat.dmg** to download it.
3. Open your Downloads folder and double-click **Code Cat.dmg**. A window opens.
4. In that window, drag **Code Cat** onto the **Applications** folder.
5. Open your Applications folder and double-click **Code Cat**.

The first time, your Mac will stop it from opening. That's expected, and the next part gets you past it.

### Getting past the security warning

You'll see a message saying Apple can't check Code Cat for malicious software.

1. Click **Done**. Don't click Move to Trash.
2. Click the Apple logo in the top left, then **System Settings**.
3. Click **Privacy & Security** in the sidebar.
4. Scroll down to **Security**, find the message about Code Cat, and click **Open Anyway**. If you only see **Open**, click that first.
5. If your Mac asks again, confirm that you want to open it.
6. Enter the password you use to log in to your Mac.

You only do this once for this copy of the app. If the button isn't there, open Code Cat again and go straight back: it only stays for about an hour after you try.

**Why this happens:** Apple scans apps for known malware when developers pay for a yearly membership and send them in. Code Cat hasn't been through that, so your Mac can't vouch for it. The warning doesn't mean something was found, but it does mean you're trusting this project instead of Apple's check. Only download Code Cat from the page above. The code is all here if you, or someone you trust, want to look first. Apple explains more in [Safely open apps on your Mac](https://support.apple.com/en-us/102445).

### Where did the cat go?

Look near the bottom right of your screen. You'll see Astra until you add your own pet, so this guide says "her" from here on. While Code Cat is running, there's also a small cat in the menu bar at the top. Click it to call her over, open her settings or quit. You can turn that icon off in her settings.

To talk to Claude, you also need the free [Claude app for Mac](https://claude.ai/download), signed in to your account.

### What your Mac will ask

It asks only when you use something that needs permission. Petting her and typing to her work either way.

| Your Mac asks about | What it's for | If you say no |
| --- | --- | --- |
| **Accessibility** | Pressing Send and starting voice for you in the Claude or ChatGPT app, and typing your message into Siri. macOS describes this as letting her control your computer, because it's a broad permission. | Your message still appears in Claude or ChatGPT, and you press Return to send it. She can't start voice in those apps, or send typed messages to Siri. |
| **Local network** | Reaching an AI model on another computer in your home, if you set one up. | That model won't answer. Everything else works. |
| **Microphone** | Turning your speech into text when you click her microphone. | Dictation won't work. Typing still does. |

When she needs Accessibility, a small card appears beside System Settings and shows you what to click. On macOS 27.3 or later you can allow just the app she's talking to, such as Claude, instead of your whole Mac. Choose that.

To change your mind later, go to **System Settings › Privacy & Security**.

## First things to try

![The three buttons under Astra, and her text box](docs/buttons.png)

- **Pet her.** Click her, then stroke her head, cheeks or body.
- **Write something.** Hover over her and click the pencil. Type, then press Return.
- **Say something.** The microphone turns speech into text. The sound wave starts a voice chat with Claude.
- **Call her.** Hold Control and Option and press A. She runs to your cursor, ready for you to type.
- **Move her.** Drag her wherever you like.
- **Leave her alone.** She looks around, watches your cursor, looks up at notifications, and dozes off when you've been away for five minutes.

## Make her yours

### Bring your own pet

Astra is only the starter pet. To use one you've made, right-click her and open **Pet**.

- **Pets ChatGPT saved on this Mac** are listed under **From ChatGPT**. Pick one.
- **For any other pet,** choose **Add Pet…** and select its picture sheet or zip file. You don't need to unzip it.

To get my kitten back, choose **Astra**. Your own pet purrs and closes its eyes when petted, but the petting hand is only drawn for Astra.

### Choose who she talks to

She talks to Claude unless you pick someone else. Right-click her and open **Talk To**.

| Choice | Where the answer appears | What you need |
| --- | --- | --- |
| Claude | The Claude app | The Claude app |
| ChatGPT | The ChatGPT app | The ChatGPT app |
| Siri | The Siri app | The Siri app, and Accessibility allowed for typing |
| Apple Intelligence | A speech bubble | Apple Intelligence turned on |
| Ollama | A speech bubble | [Ollama](https://ollama.com) and a model, on your Mac |
| Another server | A speech bubble | The address of an OpenAI-compatible server |

If you're not sure, stay with Claude. Ollama and Another server are for people who already use other AI models. Set them up under **Settings… › Talks To**.

### Settings

Right-click her and choose **Settings…** to change her size, turn off purring, noticing notifications, the keyboard shortcut or the menu bar icon, open her when you log in, or hide her while Claude is closed.

If Reduce Motion or Low Power Mode is on, she stays calmer and doesn't run.

### Remove her

If you turned on **Open at login** in her settings, turn it off. Then quit Code Cat and drag it from Applications to the Trash.

---

The rest is for people who want the technical details.

## Build from source

You need an Apple Silicon Mac with macOS 26 or later, and Xcode or its command line tools.

```bash
git clone https://github.com/CGnomazoid/code-cat.git
cd code-cat
./build.sh
open "Code Cat.app"
```

It's native Swift with no dependencies. Without an Apple Development certificate, macOS may forget the Accessibility permission each time you rebuild.

## Pet sheet format

A PNG or WebP with a transparent background, laid out as 8 columns of 192 × 208 pixel cells:

| Row | Animation |
| --- | --- |
| 1 | Sitting and blinking (eyes closed in the third frame) |
| 2, 3 | Running right, running left |
| 4 | Waving |
| 5 | Jumping |
| 6 | Sad |
| 7 | Waiting |
| 8, 9 | Two fidgets |
| 10, 11 | Looking in 16 directions, clockwise from straight up (optional) |

That's 1536 × 2288 pixels, or 1536 × 1872 without the last two rows. Other sizes with the same proportions are resized if they're 768 to 8192 pixels wide. Rows can have fewer than eight frames, and any empty row except the first falls back to sitting.

A zip should have the sheet at the top level or one folder down, named `spritesheet.webp` or `spritesheet.png`, or named by `spritesheetPath` in a `pet.json`. ChatGPT's pets are read from `~/.codex/pets` and never changed. Pets you add are copied to `~/Library/Application Support/Code Cat/Pets`.

## Claude Code plugin

With this plugin, she reacts to your [Claude Code](https://code.claude.com/docs) sessions:

```bash
claude plugin marketplace add CGnomazoid/code-cat
```

```bash
claude plugin install code-cat@code-cat
```

In new sessions, she jumps when Claude finishes, droops when it fails, and turns the small bar under her coral when it needs an answer. If that session is in the Claude app, click her to go to it.

To remove it, run `claude plugin uninstall code-cat@code-cat`.

## Privacy

Code Cat has no servers of its own and no analytics.

- **Your messages** go to whoever you chose, and their privacy terms apply. Apple Intelligence here uses the model built into your Mac, and Ollama models running on your Mac answer locally too. Any other server receives what you send it. If it needs a key, that's kept in your Mac's Keychain.
- **Dictation** uses Apple's on-device speech engine. macOS may download its speech model the first time.
- **Accessibility** is used to read the front window of the app she's talking to (Claude, ChatGPT or Siri), find the right button or text box, and check that your message is there. None of it is kept.
- **Notifications:** she checks whether a banner is showing, not what it says.
- **The Claude Code plugin** passes along an event name, session IDs and where the session is running, never what was said.

## Limits

- Automatic sending and voice press buttons in the Claude and ChatGPT apps by their English names. They won't work if the app is in another language, and an update can break them. She can still open a chat with your message filled in. Typing into the Siri app can break after an update too.
- She can't tell a notification from you opening Notification Center, so she looks over for both.
- Dictation works only in languages Apple's speech engine supports.
- If another app already uses Control-Option-A, the shortcut won't work.

## License

The code is under the [MIT License](LICENSE). Astra's artwork is under [CC BY-NC 4.0](ART-LICENSE.md): you can share and adapt it with credit, but not commercially.
