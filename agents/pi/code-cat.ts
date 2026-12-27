// Pi extension for Code Cat, a Mac desktop pet.
// Tells her when Pi finishes, fails or waits on you: the session's id and the app it runs in,
// never what was said. Does nothing if she isn't running.
//
// Install: copy this file to ~/.pi/agent/extensions/code-cat.ts
import { execFile } from "node:child_process"

const clean = (v: unknown, keep: RegExp, n: number) => String(v ?? "").replace(keep, "").slice(0, n)

function tell(what: string, ctx: any) {
  if (process.platform !== "darwin") return
  execFile("pgrep", ["-xq", "CodeCat"], (notRunning) => {
    if (notRunning) return
    const id = clean(ctx?.sessionManager?.getSessionId?.(), /[^A-Za-z0-9_-]/g, 64)
    const app = clean(process.env.__CFBundleIdentifier, /[^A-Za-z0-9.-]/g, 100)
    execFile("open", ["-g", `code-cat://${what}?id=${id}&from=pi&app=${app}`], () => {})
  })
}

export default function (pi: any) {
  let failed = false
  pi.on("agent_start", async (_event: any, ctx: any) => {
    failed = false
    tell("prompt", ctx)
  })
  pi.on("turn_end", async (event: any) => {
    if (event?.message?.stopReason === "error") failed = true
  })
  // agent_settled means Pi won't carry on by itself. Stopping it with Escape isn't a failure, so she stays put.
  pi.on("agent_settled", async (event: any, ctx: any) => {
    if (!event?.aborted) tell(failed ? "failed" : "done", ctx)
  })
  // Any extension's question or confirmation (a permission gate, for example).
  pi.on("ui_prompt_start", async (_event: any, ctx: any) => tell("needs", ctx))
  pi.on("ui_prompt_end", async (_event: any, ctx: any) => tell("prompt", ctx))
}
