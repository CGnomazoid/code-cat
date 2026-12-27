"""Checks a thoughts file the way Code Cat reads one (Sources/OwnThoughts.swift), so no line is dropped when the pet is added."""
import re
import unicodedata

KINDS = ["web", "mail", "chat", "ai", "music", "notes", "writing", "code", "terminal", "design", "photo", "video", "models", "files",
         "calendar", "numbers", "game", "reading", "call", "settings", "watching", "slides", "store", "sound"]
MOMENTS = ["opened", "returned", "switching", "early", "late", "long", "monday", "friday", "weekend", "lunch", "dinner"]
HEADINGS = ["pet", "any app"] + KINDS + MOMENTS


def check_text(text, name="pet"):
    body = text.split("BEGIN THOUGHTS", 1)[1].split("END THOUGHTS", 1)[0]
    under, seen, count = "pet", set(), 0
    for raw in body.splitlines():
        s = raw.strip()
        if not s:
            continue
        m = re.fullmatch(r"\[(.+)\]", s)
        if m:
            under = m.group(1).lower()
            assert under in HEADINGS, f"{name}: unknown heading [{under}]"
            continue
        assert 8 <= len(s) <= 110, f"{name}: wrong length: {s}"
        low = s.lower()
        bad = [b for b in ["http", "www.", "://", ".com", "@", "#", "<", ">", "^", "\\", "`", "|"] if b in low]
        assert not bad, f"{name}: has {bad}: {s}"
        assert not any(unicodedata.category(ch) in ("Cc", "Cf", "So") for ch in s), f"{name}: odd character: {s}"
        allowed = ([] if under == "pet" else ["{app}"]) + (["{time}"] if under == "long" else [])
        left = s
        for a in allowed:
            left = left.replace(a, "")
        assert "{" not in left and "}" not in left, f"{name}: blank not allowed under [{under}]: {s}"
        key = "".join(ch for ch in low if ch.isalnum())
        assert key not in seen, f"{name}: repeated: {s}"
        seen.add(key)
        count += 1
    assert 10 <= count <= 200, f"{name}: {count} thoughts"
    return count


if __name__ == "__main__":
    import glob
    import os
    for f in sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)), "thoughts", "*.txt"))):
        print(os.path.basename(f), check_text(open(f, encoding="utf-8").read(), f))
