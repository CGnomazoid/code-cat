# Pet format, version 1

A pet is its "DNA", not its artwork. A small JSON object describes the pet, and the player draws it with vector shapes on a shared skeleton. The whole pet fits in a link.

Aster as a v1 pet is about 400 bytes of JSON:

```json
{
  "v": 1,
  "name": "Aster",
  "species": "cat",
  "seed": 48213,
  "body": { "build": "small", "ears": "pointed", "tail": "long", "eyes": "round" },
  "colors": { "base": "#937767", "dark": "#37261f", "accent": "#f6efeb", "eyes": "#a59b61", "nose": "#d4a49a", "inner": "#d4a49a" },
  "markings": ["stripes", "chest", "muzzle", "socks"],
  "personality": ["nosy", "sleepy"],
  "lines": ["What are we working on?", "Is that a bug or a feature?"]
}
```

## Fields

Only `v` is required. Anything missing gets a default (Aster's look). Unknown keys are dropped.

| Field | Type | Allowed values | Default |
|---|---|---|---|
| `v` | number | `1` | required |
| `name` | string | up to 24 characters | `"Pet"` |
| `species` | string | `cat`, `fox` | `cat` |
| `seed` | integer | 0 to 2147483647 | `1` |
| `body.build` | string | `small`, `round`, `lanky` | `small` |
| `body.ears` | string | `pointed`, `folded`, `round`, `big` | species default |
| `body.tail` | string | `long`, `short`, `bushy` | species default |
| `body.eyes` | string | `round`, `almond`, `sleepy` | `round` |
| `colors.base` | color | `#rrggbb` | `#8c7361` |
| `colors.dark` | color | outline, stripes, dark markings | `#352a27` |
| `colors.accent` | color | white patches | `#f7efeb` |
| `colors.eyes` | color | iris | `#9fa64a` |
| `colors.nose` | color | nose | `#e99aa2` |
| `colors.inner` | color | inside the ears, blush | `#f2b8be` |
| `markings` | list | up to 8 of `stripes`, `chest`, `muzzle`, `socks`, `boots`, `tail-rings`, `tail-tip`, `points`, `blaze` | `[]` |
| `personality` | list | up to 3 of `nosy`, `sleepy`, `playful`, `shy`, `bold`, `chatty` | `[]` |
| `lines` | list | up to 12 strings, each up to 120 characters | `[]` |

### What the parts mean

- **Species** picks a pre-made base. `cat` uses the detailed kitten base traced from Aster's art in the Mac app (`player/bases/kitten.json`, made by `tools/bases/trace_kitten.py`). The pet's colors recolor every shade of that art. On the kitten base, the markings that apply are `stripes`, `chest`, `muzzle`, and `socks`, and `body.ears`, `body.tail`, and `body.eyes` don't change anything yet. `fox` uses the simpler drawn rig, where every part and marking applies. A player that doesn't know a species draws it as a cat.
- **Bases** are drawn once and shipped with the player, so they can be as detailed as we like without making pets bigger. New ear, tail, and eye shapes for a base come later as extra traced parts.
- **Markings** are patterns laid over the base coat: `stripes` (tabby), `chest` (bib), `muzzle` (chin and mouth), `socks` (pale paws), `boots` (dark legs), `tail-rings`, `tail-tip` (pale tip), `points` (dark face, ears, paws, and tail, like a Siamese), `blaze` (pale stripe up the forehead).
- **Personality** changes how it moves, not how it looks: `nosy` tilts its head and watches the pointer more, `sleepy` breathes slower and keeps its eyes half shut, `playful` swishes its tail, `shy` looks away more, `bold` sits taller, `chatty` talks more often.
- **Seed** drives small variations so two pets with the same settings still differ a little: stripe placement and blink timing.
- **Lines** are things the pet says. They are always shown as plain text.

## Sharing in a link

The pet goes after the `#`, so it never reaches a server:

```
https://example.com/player/#pet=<base64url of the UTF-8 JSON>
```

`base64url` is base64 with `-` for `+`, `_` for `/`, and no `=` padding. Aster's link part is about 550 characters. A later version can add a compressed form under a different key (for example `#p2=`) without breaking this one.

## Safety rules for players

Every pet that arrives is untrusted.

1. Reject input over 4096 bytes before parsing.
2. Parse as JSON only. Never evaluate it.
3. Keep only the fields above. Drop anything else.
4. Colors must match `^#[0-9a-fA-F]{6}$`; anything else falls back to the default.
5. Enum values outside the allowed lists fall back to the default.
6. Strip control characters from strings and cut them to their length caps.
7. Show `name` and `lines` as text only (`textContent`), never as HTML or SVG markup.
8. If `v` is higher than the player knows, draw what it can and ignore the rest.

## Versioning

`v` goes up only when a field's meaning changes. Adding new optional fields or new allowed values keeps `v` at 1, because older players fall back to defaults for anything they don't recognize.
