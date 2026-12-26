// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Reads out/transcript.jsonl, checks that the agent really read its data, and files the new findings.
import { execFileSync } from 'node:child_process'
import { appendFileSync, readFileSync, writeFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

const REPO = 'johnib/mathtype-revival'

/** The report, or an error: a job that could not read the data must fail, not say "no problems". */
export function readReport(jsonl, { mcpServer, requiredTool }) {
  const rows = jsonl.split('\n').filter(Boolean).map(l => JSON.parse(l))
  const server = rows.find(r => r.type === 'system' && r.subtype === 'init')?.mcp_servers?.find(s => s.name === mcpServer)
  if (['failed', 'needs-auth'].includes(server?.status)) throw new Error(`MCP server ${mcpServer}: ${server.status}`)
  const blocks = rows.flatMap(r => Array.isArray(r.message?.content) ? r.message.content : [])
  const calls = new Set(blocks.filter(b => b.type === 'tool_use' && b.name === requiredTool).map(b => b.id))
  if (!blocks.some(b => b.type === 'tool_result' && calls.has(b.tool_use_id) && !b.is_error)) throw new Error(`No call of ${requiredTool} worked`)
  const result = rows.findLast(r => r.type === 'result')
  if (!result || result.is_error) throw new Error(`Claude failed: ${result?.subtype ?? 'no result'}`)
  if (!result.structured_output) throw new Error('No structured report')
  return result.structured_output
}

/** No key, mention or HTML: the text comes from a model that read untrusted data. */
export const clean = s => {
  if (/sk-ant-|github_pat_|gh[pos]_|hc[a-z]{1,3}k_/i.test(s)) throw new Error('The report has text that looks like a key')
  return s.replace(/@(?=\w)/g, '@\u200b').replace(/</g, '&lt;')
}
/** For the public issue: also no UUID, no hex ID and no link except to GitHub. */
export const cleanPublic = s => clean(s)
  .replace(/https?:\/\/(?!github\.com\/johnib\/)\S+/gi, '[removed]')
  .replace(/\b[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\b/gi, '[removed]')
  .replace(/\b(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{8,}\b/gi, '[removed]')

export const marker = (agent, fp) => `<!-- agent: ${agent}, fingerprint: ${fp} -->`

/** Which findings are new. Two checks: the number that the agent found, and the fingerprint. */
export function plan(agent, items, issues) {
  const seen = new Set()
  return items.slice(0, 5).map(item => {
    if (!/^[a-z0-9_.-]{3,80}$/.test(item.fingerprint)) throw new Error('Bad fingerprint')
    const known = issues.find(i => i.number === item.existing_issue)
      ?? issues.find(i => i.state === 'OPEN' && i.body.includes(marker(agent, item.fingerprint)))
    const twice = seen.has(item.fingerprint)
    seen.add(item.fingerprint)
    return { item, existing: known?.number, isNew: !known && !twice }
  })
}

export const body = (agent, item) => [marker(agent, item.fingerprint),
  `**Severity:** ${item.severity}`, `## Evidence\n${cleanPublic(item.evidence)}`,
  `## Cause\n${cleanPublic(item.cause)}`, `## What to change\n${cleanPublic(item.action)}`,
  `_The ${agent} agent found this automatically._`].join('\n\n')

function main() {
  const agent = process.env.AGENT
  const config = JSON.parse(readFileSync(`agents/${agent}/agent.json`, 'utf8'))
  const report = readReport(readFileSync('out/transcript.jsonl', 'utf8'), config)
  const gh = (...a) => execFileSync('gh', a, { encoding: 'utf8', maxBuffer: 256e6 }).trim()
  const issues = JSON.parse(gh('issue', 'list', '-R', REPO, '--state', 'all', '--limit', '2000', '--json', 'number,state,body'))
  const lines = plan(agent, report.items, issues).map(({ item, existing, isNew }) => {
    let where = existing ? `already in https://github.com/${REPO}/issues/${existing}` : isNew ? 'new (dry run, not filed)' : 'two times in this report'
    if (isNew) {
      writeFileSync('out/body.md', body(agent, item))
      if (process.env.DRY_RUN !== 'true') where = gh('issue', 'create', '-R', REPO, '--title', cleanPublic(item.title),
        '--body-file', 'out/body.md', ...config.labels.flatMap(l => ['--label', l]))
    }
    return `- **${item.severity}** ${cleanPublic(item.title)}: ${where}`
  })
  const text = `## Findings of the ${agent} agent\n${lines.join('\n') || 'None.'}\n`
  console.log(text)
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, text)
}
if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) main()
