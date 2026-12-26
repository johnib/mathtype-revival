// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Reads out/transcript.jsonl, checks that the agent really read its data, and files the new findings.
import { execFileSync } from 'node:child_process'
import { appendFileSync, readFileSync, writeFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { allowed } from './guard.mjs'

const REPO = 'johnib/mathtype-revival'

// Not the owner: the relay files the reports of app users under that name.
const BOT = ['app/github-actions', 'github-actions', 'github-actions[bot]']

/** The findings, or an error: a job that could not read the data must fail, not say "no problems". */
export function readReport(jsonl, { mcpServer, requiredTool, requiredInput, dataPattern }) {
  const rows = jsonl.split('\n').filter(Boolean).map(l => JSON.parse(l))
  const server = rows.find(r => r.type === 'system' && r.subtype === 'init')?.mcp_servers?.find(s => s.name === mcpServer)
  if (['failed', 'needs-auth'].includes(server?.status)) throw new Error(`MCP server ${mcpServer}: ${server.status}`)
  const blocks = rows.flatMap(r => Array.isArray(r.message?.content) ? r.message.content : [])
  const results = new Map(blocks.filter(b => b.type === 'tool_result').map(b => [b.tool_use_id, b]))
  const uses = blocks.filter(b => b.type === 'tool_use')
  // The second lock after guard.mjs: nothing is filed when a call outside the allowed data worked.
  if (uses.some(u => !allowed(u.name, u.input, requiredInput) && results.get(u.id)?.is_error !== true)) throw new Error('A tool call went outside the allowed data')
  const calls = uses.filter(u => u.name === requiredTool).map(u => results.get(u.id))
  const good = calls.filter(r => r && !r.is_error)
  if (!good.some(r => new RegExp(dataPattern).test(JSON.stringify(r.content)))) throw new Error(`No call of ${requiredTool} gave data`)
  // Some calls fail because the agent wrote a wrong query, and it tries again. Most of them: the data was not there.
  if (calls.length > 2 * good.length) throw new Error(`${calls.length - good.length} of ${calls.length} calls of ${requiredTool} failed`)
  const result = rows.findLast(r => r.type === 'result')
  if (!result || result.is_error) throw new Error(`Claude failed: ${result?.subtype ?? 'no result'}`)
  if (!result.structured_output) throw new Error('No structured report')
  return result.structured_output
}

/** The IDs in what the agent read. A part of one must not go into an issue. */
export const idsIn = jsonl => new Set((jsonl.match(/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|(?<![0-9a-f])([0-9a-f]{32}|[0-9a-f]{16})(?![0-9a-f])/gi) ?? []).map(s => s.toLowerCase()))

/** Text for a public issue. It comes from a model that read untrusted data. */
export function cleanPublic(text, ids = new Set()) {
  if (/\b(sk-ant-|github_pat_|gh[pousr]_|hc[a-z]{1,3}k_)[\w-]{8,}/i.test(text)) throw new Error('The text has something that looks like a key')
  let out = text
  for (const id of ids) out = out.replaceAll(new RegExp(id, 'gi'), '[removed]')
  return out
    .replace(/(?:https?:)?\/\/[^\s)>\]]+/gi, u => /^https:\/\/github\.com\/johnib\/mathtype-revival\/(issues|pull)\/\d+[.,;:]*$/.test(u) ? u : '[removed]')
    .replace(/\b(www\.|[\w-]+\.honeycomb\.io)[^\s)>\]]*/gi, '[removed]')
    .replace(/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/gi, '[removed]')
    .replace(/[0-9a-f]{4}(-[0-9a-f]{4})+/gi, g => [...ids].some(id => id.includes(g.toLowerCase())) ? '[removed]' : g)
    .replace(/(?<![0-9a-z])[0-9a-f]{6,}(?![0-9a-z])/gi, h => {
      const known = [...ids].some(id => id.startsWith(h.toLowerCase()))
      return known || (h.length >= 8 && /\d/.test(h) && /[a-f]/i.test(h)) ? '[removed]' : h
    })
    // An invisible character stops links, images, entities, mentions and tags, also in code.
    .replace(/\](?=[([:])/g, ']\u200b').replace(/&(?=#|\w+;)/g, '&\u200b').replace(/@(?=\w)/g, '@\u200b').replace(/<(?=[a-z!/?])/gi, '<\u200b')
}

export const marker = (agent, fp) => `<!-- agent: ${agent}, fingerprint: ${fp} -->`

/** Which findings are new. Two checks: the number that the agent found, and the fingerprint. */
export function plan(agent, items, issues) {
  const seen = new Set()
  return items.slice(0, 5).map(item => {
    if (!/^[a-z0-9_.-]{3,80}$/.test(item.fingerprint)) throw new Error('Bad fingerprint')
    // Open, or closed with no fix ("not planned"): do not file it again. Anyone can copy a marker into an issue.
    const known = issues.find(i => i.number === item.existing_issue)
      ?? issues.find(i => (i.state === 'OPEN' || i.stateReason !== 'COMPLETED') && BOT.includes(i.author?.login) && i.body.startsWith(marker(agent, item.fingerprint)))
    const twice = seen.has(item.fingerprint)
    seen.add(item.fingerprint)
    return { item, existing: known?.number, isNew: !known && !twice }
  })
}

export const body = (agent, item, ids) => [marker(agent, item.fingerprint),
  `**Severity:** ${item.severity}`, `## Evidence\n${cleanPublic(item.evidence, ids)}`,
  `## Cause\n${cleanPublic(item.cause, ids)}`, `## What to change\n${cleanPublic(item.action, ids)}`,
  `_The ${agent} agent found this automatically._`].join('\n\n')

function main() {
  const agent = process.env.AGENT
  const config = JSON.parse(readFileSync(`agents/${agent}/agent.json`, 'utf8'))
  const transcript = readFileSync('out/transcript.jsonl', 'utf8')
  const report = readReport(transcript, config)
  const ids = idsIn(transcript)
  const gh = (...a) => execFileSync('gh', a, { encoding: 'utf8', maxBuffer: 256e6 }).trim()
  const issues = JSON.parse(gh('issue', 'list', '-R', REPO, '--state', 'all', '--limit', '2000', '--json', 'number,state,stateReason,author,body'))
  const lines = plan(agent, report.items, issues).map(({ item, existing, isNew }) => {
    let title, text
    try {
      title = cleanPublic(item.title, ids)
      text = body(agent, item, ids)
    } catch (e) {
      process.exitCode = 1 // file the others, then fail the job
      return `- A finding was not filed. ${e.message}`
    }
    let where = existing ? `already in https://github.com/${REPO}/issues/${existing}` : isNew ? 'new (dry run, not filed)' : 'two times in this report'
    if (isNew && process.env.DRY_RUN !== 'true') {
      writeFileSync('out/body.md', text)
      where = gh('issue', 'create', '-R', REPO, '--title', title, '--body-file', 'out/body.md', ...config.labels.flatMap(l => ['--label', l]))
    }
    return `- **${item.severity}** ${title}: ${where}`
  })
  const text = `## Findings of the ${agent} agent\n${lines.join('\n') || 'None.'}\n`
  console.log(text)
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, text)
}
if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) main()
