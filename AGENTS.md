# Code Cat

Keep replies brief. Limit tool output to relevant lines and errors.

Native Swift/AppKit, macOS 26+. Build with `./build.sh`. Never weaken the checks.

Check only what you changed: `./check.sh` picks parts from your changes, `./check.sh bar` runs one, `./check.sh list` names them. A small change such as an icon needs one part, not the rest. Inspect affected screenshots. Run `./check.sh all` only before a release or when a change reaches across the app. Checks stay off the screen; don't use `--in-front` unless asked, and don't open the app over the user's work to look at small changes.

Consult `HANDOFF.md` for feature details and before shipping. Preserve others’ work and keep personal details out of commits. Ship finished work to `nightly` per the handoff unless directed otherwise. Never force-push. Only Colin can authorize merging to `main`, which publishes a release.
