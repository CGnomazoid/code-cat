// OpenCode plugin for Code Cat, a Mac desktop pet.
// Tells her when a session finishes, fails or needs you: the session's id and the app it runs in,
// never what was said. Does nothing if she isn't running.
//
// Install: copy this file to ~/.config/opencode/plugins/code-cat.js
// It works with OpenCode 1.x (server) and 2.x (setup) plugin loaders.
import { execFile } from "node:child_process"

const clean = (v, keep, n) => String(v ?? "").replace(keep, "").slice(0, n)

function tell(what, session) {
  if (process.platform !== "darwin") return
  execFile("pgrep", ["-xq", "CodeCat"], (notRunning) => {
    if (notRunning) return
    const id = clean(session, /[^A-Za-z0-9_-]/g, 64)
    const app = clean(process.env.__CFBundleIdentifier, /[^A-Za-z0-9.-]/g, 100)
    execFile("open", ["-g", `code-cat://${what}?id=${id}&from=opencode&app=${app}`], () => {})
  })
}

// A session that errored also goes idle afterwards; she shouldn't droop and then jump.
const errored = new Set()

function hear(event) {
  const p = event?.properties ?? event?.data ?? {}
  const id = p.sessionID ?? p.sessionId ?? p.info?.sessionID ?? ""
  switch (event?.type) {
    case "session.error":
      errored.add(id)
      if (p.error?.name !== "MessageAbortedError") tell("failed", id) // stopping it yourself isn't a failure
      return
    case "session.idle":
      if (!errored.delete(id)) tell("done", id)
      return
    case "permission.asked":
    case "permission.updated":
    case "question.asked":
      return tell("needs", id)
    case "permission.replied":
    case "question.replied":
    case "question.rejected":
      return tell("prompt", id)
  }
}

export default {
  id: "code-cat",
  // OpenCode 1.x
  server: async () => ({ event: async ({ event }) => hear(event) }),
  // OpenCode 2.x
  setup(ctx) {
    const stop = new AbortController()
    ;(async () => {
      for await (const event of ctx.event.subscribe({ signal: stop.signal })) hear(event)
    })().catch(() => {})
    return () => stop.abort()
  },
}
