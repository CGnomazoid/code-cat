"""Hermes Agent plugin for Code Cat, a Mac desktop pet.

Tells her when a turn finishes, fails or needs you: the session's id and the app it runs in,
never what was said. Does nothing if she isn't running, or off a Mac.
"""
import os
import re
import subprocess
import sys

_told = set()  # turns she already knows are running


def _clean(value, keep, n):
    return re.sub(keep, "", str(value or ""))[:n]


def _tell(what, session):
    try:
        if sys.platform != "darwin":
            return
        if subprocess.run(["pgrep", "-xq", "CodeCat"]).returncode != 0:
            return
        sid = _clean(session, r"[^A-Za-z0-9_-]", 64)
        app = _clean(os.environ.get("__CFBundleIdentifier"), r"[^A-Za-z0-9.-]", 100)
        subprocess.Popen(["open", "-g", f"code-cat://{what}?id={sid}&from=hermes&app={app}"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass  # never get in Hermes' way


def _started(session_id=None, turn_id=None, **kwargs):
    key = (session_id, turn_id)
    if key in _told:
        return
    if len(_told) > 200:
        _told.clear()
    _told.add(key)
    _tell("prompt", session_id)


def _ended(session_id=None, completed=None, failed=None, interrupted=None, **kwargs):
    if failed:
        _tell("failed", session_id)
    elif completed and not interrupted:
        _tell("done", session_id)


# Approvals name the session by its key, so the matching answer uses the same one.
def _asking(session_id=None, session_key=None, **kwargs):
    _tell("needs", session_id or session_key)


def _answered(session_id=None, session_key=None, **kwargs):
    _tell("prompt", session_id or session_key)


def register(ctx):
    for name, fn in [("pre_llm_call", _started), ("on_session_end", _ended),
                     ("pre_approval_request", _asking), ("post_approval_response", _answered),
                     ("on_human_input_request", _asking), ("on_human_input_resolved", _answered)]:
        try:
            ctx.register_hook(name, fn)
        except Exception:
            pass  # an older Hermes without this hook
