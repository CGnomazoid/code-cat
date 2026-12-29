# Pet format, version 1

A pet is a few hundred bytes of JSON. It picks one of the pre-made pets (the same sprite art as the Mac app) and says how to change it. The player draws the pet from the art it ships with, so the art can be as detailed as the app's while the pet itself stays small enough to fit in a link.

```json
{
  "v": 1,
  "name": "Marmalade",
  "pet": "astra",
  "coat": "#d9873f",
  "eyes": "#c9a636",
  "personality": ["playful", "chatty"],
  "lines": ["Snack time?", "Play with me!"]
}
```

That is about 150 bytes.

## Fields

Only `v` is required. Unknown keys are dropped.

| Field | Type | Allowed values | Default |
|---|---|---|---|
| `v` | number | `1` | required |
| `name` | string | up to 24 characters | the pet's own name |
| `pet` | string | `astra`, `maple`, `sprocket`, `pinch`, `mochi`, `pip` | `astra` |
| `coat` | color | `#rrggbb` | the art's own colors |
| `eyes` | color | `#rrggbb`, only for pets whose art supports it (Astra for now) | the art's own colors |
| `personality` | list | up to 3 of `nosy`, `sleepy`, `playful`, `shy`, `bold`, `chatty` | `[]` |
| `lines` | list | up to 12 strings, each up to 120 characters | `[]` |

- **pet** picks the sprite art. Astra uses the app's full sheet, including the 16 gaze poses, so she looks at your pointer. The others use their move strips.
- **coat** recolors the fur. The player finds the art's fur by its hue, works out the art's average fur color, and moves every fur pixel by the difference, so all the shading, stripes, and outlines stay. White patches, pink ears and nose, and eyes keep their colors.
- **eyes** does the same for the irises.
- **personality** changes what it does, not how it looks: `playful` runs and jumps more, `sleepy` moves less and idles slower, `nosy` watches the pointer longer and acts curious, `bold` waves more, `shy` only glances at the pointer, `chatty` talks more often.
- **lines** are things the pet says, always shown as plain text.

## Sharing in a link

The pet goes after the `#`, so it never reaches a server:

```
https://example.com/player/#pet=<base64url of the UTF-8 JSON>
```

`base64url` is base64 with `-` for `+`, `_` for `/`, and no `=` padding.

## Safety rules for players

Every pet that arrives is untrusted.

1. Reject input over 4096 bytes before parsing.
2. Parse as JSON only. Never evaluate it.
3. Keep only the fields above. Drop anything else.
4. Colors must match `^#[0-9a-fA-F]{6}$`; anything else is ignored.
5. An unknown `pet` falls back to `astra`. The older id `aster` means `astra` too.
6. Strip control characters from strings and cut them to their length caps.
7. Show `name` and `lines` as text only, never as HTML or SVG markup.
8. If `v` is higher than the player knows, draw what it can and ignore the rest.

## Versioning

`v` goes up only when a field's meaning changes. New pets, new optional fields, or new allowed values keep `v` at 1, because older players fall back to defaults for anything they don't recognize.
