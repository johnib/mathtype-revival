// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Writes existing-issues.jsonl: every issue of the app, one on each line, for the duplicate check.
import { execFileSync } from 'node:child_process'
import { writeFileSync } from 'node:fs'

const issues = JSON.parse(execFileSync('gh', ['issue', 'list', '-R', 'johnib/mathtype-revival', '--state', 'all',
  '--limit', '2000', '--json', 'number,state,stateReason,title,closedAt,labels,body'], { encoding: 'utf8', maxBuffer: 256e6 }))
if (!issues.length) throw new Error('No issues: the duplicate check cannot work')
writeFileSync('existing-issues.jsonl', issues.map(i => JSON.stringify(
  { ...i, labels: i.labels.map(l => l.name), body: i.body.slice(0, 1500) })).join('\n') + '\n')
console.log(`${issues.length} issues`)
