# Extra pets

Five more pets that come with Code Cat. Pick one in the welcome guide's first page, or right-click your pet and open **Choose Pet**. `build.sh` unpacks these files into the app. Each is also a normal pet file you can share: double-click a `.codepet` to add it.

| Pet | |
|---|---|
| **Maple** ♀ | A red fox who keeps a list of everything she's going to sniff later. |
| **Sprocket** ♂ | A tiny robot who runs on compliments and the occasional firmware update. |
| **Pinch** ♂ | A warm little crab with strong opinions about tidy code and soft sand. |
| **Mochi** ♀ | A pink axolotl who smiles at everything, including problems. |
| **Pip** ♂ | A brave duckling who follows your cursor like it's his mother. |

Each comes with 30 thoughts of its own. They're drawn by code: `python3 tools/pets/make_pets.py` redraws them all from `tools/pets/critters.py`, with their thoughts from `tools/pets/thoughts/`.
