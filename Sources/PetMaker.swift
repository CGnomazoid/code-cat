import AppKit

/// The prompts that have ChatGPT make a pet, and where its app keeps the pet maker.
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

    /// For the ChatGPT app, whose skill knows the layout and saves the pet where Code Cat looks.
    static func prompt(name: String, details: String, style: String, gender: Gender = .unset) -> String {
        """
        Use $hatch-pet to make a desktop pet from the photo I attached.

        \(about(name, details, style, gender))

        - Match the photo: same markings, colors, ears, eyes and body shape. If the two sides look different, don't mirror them.
        - No clothes or accessories unless they're in the photo.
        - Make the idle animation a slow blink, sitting and facing me, with both eyes fully closed in the third frame.

        In pet.json, also add "species" (what kind of animal it is, in a word or two, like hamster) and "description" (one short line about its look and personality).

        THEN ITS THOUGHTS: \(OwnThoughts.ask(name: name, about: details, gender: gender, then: "Save that block as thoughts.txt, next to pet.json."))

        \(handOff)
        """
    }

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

        THE IMAGE: one PNG named spritesheet.png, exactly 1536 x 2288 pixels, with a transparent background. It's a grid of 8 columns and 11 rows. Every cell is 192 x 208 pixels and holds one frame. Stand the pet on the same ground line in every cell, about 7 pixels above the cell's bottom, and keep all of it inside its cell with space around it. Leave unused cells empty.

        ROWS, top to bottom, frames left to right:
        1. Sitting, facing me, blinking slowly: 7 frames, both eyes fully closed in frame 3.
        2. Running to the right, side view: 8 frames.
        3. Running to the left: row 2 mirrored.
        4. Sitting and waving one front paw: 4 frames.
        5. Jumping: crouch, leap, land: 5 frames.
        6. Sad: ears and head droop, then recover: 8 frames.
        7. Waiting: sitting up, looking at me hopefully: 6 frames.
        8. Batting at something with a paw: 6 frames.
        9. Curious: leaning in and sniffing: 6 frames.
        10. Sitting still while only the head looks around, clockwise: up, up and slightly right, up-right, right and slightly up, right, right and slightly down, down-right, down and slightly right.
        11. The same, carrying on clockwise: down, down and slightly left, down-left, left and slightly down, left, left and slightly up, up-left, up and slightly left.

        HOW:
        - Match the photo: same colors, markings, ears and body shape. No clothes or accessories unless they're in the photo.
        - Build the pet from a few shapes with settings for each pose (head tilt, where the eyes look, eyes open or closed, paw raised, legs swinging), so every frame is the same pet.
        - No text, grid lines, shadows or scenery.
        - Before you finish, draw the whole sheet on a light background, look at it, and fix anything that looks wrong or touches a cell's edge.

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

        THE IMAGE: one PNG, exactly 1536 x 2288 pixels, with a transparent background. It's a grid of 8 columns and 11 rows. Every cell is 192 x 208 pixels and holds one frame.

        ROWS, top to bottom, 8 frames each, left to right:
        1. Sitting, facing me, blinking slowly. Eyes fully closed in frame 3.
        2. Running to the right, side view.
        3. Running to the left, side view.
        4. Sitting and waving one front paw.
        5. Jumping: crouch, leap, land.
        6. Sad: ears and head droop.
        7. Waiting: sitting up, looking at me hopefully.
        8. Batting at something with a paw.
        9. Curious: leaning in and sniffing.
        10. Sitting still while the head looks around, clockwise: up, up and slightly right, up-right, right and slightly up, right, right and slightly down, down-right, down and slightly right.
        11. The same, carrying on clockwise: down, down and slightly left, down-left, left and slightly down, left, left and slightly up, up-left, up and slightly left.

        RULES:
        - Match the photo: same markings, colors, ears, eyes and body shape in every frame.
        - Same size and same ground line in every frame. In rows 10 and 11 only the head moves.
        - Keep the whole pet inside its own cell, with empty space around it.
        - No text, grid lines, shadows, scenery or extra objects.

        AFTER THE IMAGE: \(OwnThoughts.ask(name: name, about: details, gender: gender, then: "Show the block after the image, so I can copy it. I'll paste it into Code Cat: right-click my pet, then Choose Pet > Write New Thoughts > Paste Thoughts."))
        """
    }

    static func link(_ prompt: String) -> URL { URL(string: DesktopApp.chatGPT.link!(prompt))! }
}
