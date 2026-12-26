// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// A PreToolUse hook: it blocks each MCP call that does not have the `requiredInput` of agent.json. The key
// of an agent can read more than its own data, and the data that Claude reads is untrusted.
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

export const allowed = (name, input, required) => !name.startsWith('mcp__') ||
  Object.entries(required).every(([k, v]) => input?.[k] === v)

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  try {
    const { requiredInput } = JSON.parse(readFileSync(`agents/${process.env.AGENT}/agent.json`, 'utf8'))
    const call = JSON.parse(readFileSync(0, 'utf8'))
    if (allowed(call.tool_name, call.tool_input, requiredInput)) process.exit(0)
    console.error(`Blocked: this agent must call the tool with ${JSON.stringify(requiredInput)}`)
  } catch { console.error('Blocked: the guard failed') }
  process.exit(2)
}
