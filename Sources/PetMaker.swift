import AppKit

/// Pet creation prompts for ChatGPT and Claude.
enum PetMaker {
    /// ChatGPT's own pet-making skill. It's added the first time someone chooses Create pet.
    static let skill = URL.homeDirectory.appending(path: ".codex/skills/hatch-pet/SKILL.md")
    static var isOn: Bool { FileManager.default.fileExists(atPath: skill.path) }
    static let settings = URL(string: "codex://settings")!
    static let download = URL(string: "https://chatgpt.com/download")!
    static let website = URL(string: "https://chatgpt.com/")!

    static let styles = ["Cartoon", "Pixel art", "Plush toy", "Painted"]

    private static func look(_ style: String) -> String {
        switch style {
        case "Pixel art": "pixel art"
        case "Plush toy": "a soft plush toy"
        case "Painted": "a soft painted illustration"
        default: "a flat 2D cartoon with clean dark outlines"
        }
    }

    private static func about(_ name: String, _ details: String, _ style: String, _ gender: Gender) -> String {
        func tidy(_ s: String, _ most: Int) -> String {
            String(s.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(most))
        }
        let n = tidy(name, 40), d = tidy(details, 600)
        return ["Name: " + (n.isEmpty ? "pick a short, cute one" : n), "My pet is " + gender.kind, d.isEmpty ? nil : "About my pet: " + d, "Style: " + look(style)]
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// For the ChatGPT app, which can use its pet skill for the design.
    static func prompt(name: String, details: String, style: String, gender: Gender = .unset) -> String {
        """
        Use $hatch-pet to design a desktop pet from the photo I attached. For the downloadable Code Cat version, follow the full layout below instead of the skill's shorter sheet. Use code to assemble and verify the PNG.

        \(about(name, details, style, gender))

        \(layout)

        In pet.json, set displayName, spritesheetPath to spritesheet.png and thoughtsPath to thoughts.txt. Also add "species" (what kind of animal it is, in a word or two, like hamster) and "description" (one short line about its look and personality).

        THEN ITS THOUGHTS: \(OwnThoughts.ask(name: name, about: details, gender: gender, then: "Save that block as thoughts.txt, next to pet.json."))

        \(handOff)
        """
    }

    /// The full sheet keeps the original 11 rows, then adds turns, quiet moments and being carried.
    private static let layout = """
        Draw one transparent RGBA PNG named spritesheet.png, exactly 1536 × 3952 pixels. Use an 8-column, 19-row grid of 192 × 208 cells. Number rows from 1 at the top, columns from 1 at the left. Fill all 152 cells. Render each pose on its own transparent canvas and paste at x=(column−1)×192, y=(row−1)×208.

        Match the photo’s colors, markings, ears, eyes and body shape. Keep asymmetric markings on the correct side. Only include accessories shown in the photo.
        Use the same scale throughout. Center the pet, with its feet at y=201 in each cell except when airborne or carried. Leave at least 7 pixels clear around the silhouette. No text, grid, shadows, scenery or props.
        Keep the sitting body fixed during blinks and head turns. Leave room above and beside the head for Code Cat to tilt it to music.

        Rows 1–9, eight frames each, left to right:
        1. Sitting facing the viewer. Eyes open, half closed, fully closed, half open, open, open, open, open. Match the head position in columns 1 and 3 exactly.
        2. Run right in profile, one complete stride.
        3. Run left in profile, one complete stride, preserving asymmetric markings.
        4. Sit, raise a front paw, wave twice, lower it.
        5. Crouch, push off, rise, peak, descend, touch down, crouch, stand.
        6. Sad: lower ears and head, pause, recover.
        7. Wait hopefully: sit tall, look up, perk ears, settle.
        8. Bat with a front paw: reach, swipe, withdraw, repeat.
        9. Curious: lean forward, sniff twice, settle.

        Rows 10–15 use the same seated pose as row 1 column 1. Turn the head AND aim the eyes toward these screen directions, in column order:
        10. Up, up slightly right, up-right, right slightly up, right, right slightly down, down-right, down slightly right.
        11. Down, down slightly left, down-left, left slightly down, left, left slightly up, up-left, up slightly left.
        12. One third of the way from facing forward to each pose in row 10.
        13. Two thirds of the way to each pose in row 10.
        14. One third of the way to each pose in row 11.
        15. Two thirds of the way to each pose in row 11.

        16. Groom: sit, lift paw, bring to mouth, lick, pull back, lick, lower paw, sit.
        17. Yawn: sit, squint, open mouth, stretch wide, hold, close mouth, relax, sit.
        18. Sleep: sit drowsily, crouch, tuck paws, curl up with eyes closed, breathe out, rise slightly, breathe in, settle. Keep the last four poses curled up with eyes shut, changing the chest height subtly for a seamless breathing loop.
        19. Carried gently by the scruff, like a mother cat carries a kitten. Side view facing right. Draw NO hand: Code Cat adds its own, coming from the upper left. In all eight columns the scruff (the back of the neck, just behind the head) is at exactly x=96, y=90 in the cell, with a small fold of loose skin pulled up there. Keep the head upright to the right of that point and the body below it, and keep the tail and everything else out of the area above and left of it. Calm, trusting face, never scared or hurt.
            Column 1: just lifted, body still level, paws leaving the floor. Columns 2–7: hanging relaxed, body straight down, paws tucked forward, tail dangling, swaying very slightly in a seamless loop. Column 8: just let go, no pulled-up skin, body level again, paws reaching for the floor.
            A pet without a neck or fur hangs from the upper back of its body, at the same point.

        Preview the sheet on a light background. Check the final PNG for transparent margins and all 152 populated cells. Preview the direction rows, the blink, the sleep loop and the carried loop, and check the scruff stays at the same point across row 19. Fix any missing or misplaced poses before delivery.
        """

    /// The same ending for every maker: one file to download, which Code Cat's Import takes as it is.
    /// Cloud chats can't reach this Mac, and left to themselves they tell people to unzip it into folders with Terminal.
    private static let handOff = """
        LAST: Put pet.json, the sprite sheet and thoughts.txt together in one .zip file and give it to me to download. Don't try to install it on my Mac, and don't tell me about folders, Terminal or restarting anything. End your answer with exactly this: "Download it, then click Import in Code Cat."
        """

    /// For the Claude app, which draws the pet itself with code. It comes out as a cartoon of the photo.
    static func claudePrompt(name: String, details: String, style: String, gender: Gender = .unset) -> String {
        """
        Make a desktop pet for Code Cat, a Mac app, from the photo I attached. Draw it yourself with code, such as Python with Pillow or cairo, as a cute cartoon: soft colors, clean dark outlines and big friendly eyes.

        \(about(name, details, style, gender))

        \(layout)

        HOW:
        - Build the pet from a few shapes with settings for each pose (head tilt, where the eyes look, eyes open or closed, paw raised, legs swinging), so every frame is the same pet.

        THEN ITS THOUGHTS: \(OwnThoughts.ask(name: name, about: details, gender: gender, then: "Save that block as thoughts.txt."))

        ITS CARD: pet.json with exactly these keys: {"displayName": "\(name.isEmpty ? "the name you picked" : String(name.prefix(40)))", "spritesheetPath": "spritesheet.png", "thoughtsPath": "thoughts.txt", "gender": "\(gender.rawValue)", "species": "what kind of animal it is, in a word or two, like hamster", "description": "one short line about its look and personality"}

        \(handOff)
        """
    }

    /// Opens a new chat in the Claude app with the prompt filled in, or an empty one with the prompt on the clipboard if it's too long for a link.
    static func claudeLink(_ prompt: String) -> URL {
        guard prompt.count < DesktopApp.maxPrompt else {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(prompt, forType: .string)
            return URL(string: DesktopApp.claude.link!(nil))!
        }
        return URL(string: DesktopApp.claude.link!(prompt))!
    }

    /// For ChatGPT anywhere else, which has to be told the whole layout.
    static func websitePrompt(name: String, details: String, style: String, gender: Gender = .unset) -> String {
        """
        Make a sprite sheet of the pet in the photo I attached, for an animated desktop pet.

        \(about(name, details, style, gender))

        Use code to draw or assemble the frames and export the PNG for download.

        \(layout)

        AFTER THE IMAGE: \(OwnThoughts.ask(name: name, about: details, gender: gender, then: "Show the block after the image, so I can copy it. I'll paste it into Code Cat: right-click my pet, then Choose Pet > Write New Thoughts > Paste Thoughts."))
        """
    }

    static func link(_ prompt: String) -> URL { URL(string: DesktopApp.chatGPT.link!(prompt))! }
}
