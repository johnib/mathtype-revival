// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// The report relay (#371): the app posts a bug report here, and the relay files it as an issue
// in the repository with a token that only the relay holds (a Worker secret). The app never holds
// a token, and the user never sees where the report goes.
//
// POST /report  JSON (schema 1, below)  ->  201 {"number": N}
// Errors: 400 bad report, 404, 405, 413 too large, 429 too many (Retry-After),
//         502 GitHub failed, 503 not configured. The app keeps the report and sends it again on
//         429, 5xx and network errors, and drops it on other 4xx.
//
// It logs no report content, and it never publishes the email or the install ID.

export const MAX_BODY = 64 * 1024;

const UUID = /^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$/;
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,189}\.[^\s@]{2,}$/;

/** The fields the relay accepts; anything else is dropped. [name, required, max length, pattern] */
const FIELDS = [
  ["id", true, 36, UUID],
  ["installID", true, 36, UUID],
  ["createdAt", true, 40, /^[0-9T:.+Z-]+$/],
  ["whatHappened", true, 5000, null],
  ["email", false, 254, null],
  ["appVersion", true, 40, null],
  ["build", true, 40, null],
  ["macOS", true, 40, null],
  ["pagesVersion", false, 40, null],
  ["lastError", false, 20, /^MTR-\d{3}$/],
  ["diagnostics", true, 40000, null],
];

function json(status, value, headers = {}) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "content-type": "application/json", ...headers },
  });
}

/** The report with only the schema's fields, or null when a field is missing or wrong. */
export function clean(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw) || raw.schema !== 1) return null;
  const out = { schema: 1 };
  for (const [name, required, max, pattern] of FIELDS) {
    const v = raw[name];
    if (v === undefined || v === null || v === "") {
      if (required && name !== "whatHappened") return null;
      if (required) out[name] = "";
      continue;
    }
    if (typeof v !== "string" || v.length > max) return null;
    if (pattern && !pattern.test(v)) return null;
    out[name] = v;
  }
  if (out.email && !EMAIL.test(out.email)) delete out.email;
  return out;
}

/** A code fence longer than any backtick run in `text`, so the text cannot close it. */
export function fence(text) {
  const runs = String(text).match(/`+/g) ?? [];
  const longest = runs.reduce((m, r) => Math.max(m, r.length), 0);
  return "`".repeat(Math.max(3, longest + 1));
}

function block(text) {
  const f = fence(text);
  return `${f}\n${text}\n${f}`;
}

/** Short values for the table: no line breaks, pipes or markup. */
function cell(v) {
  return v ? String(v).replace(/[^\w .,()+:-]/g, "").slice(0, 40) || "?" : "none";
}

export function buildIssue(r) {
  const first = (r.whatHappened ?? "").split("\n").map((s) => s.trim()).find((s) => s) ?? "";
  // No mentions or issue links in the title.
  const short = first.replace(/[@#`<>\u0000-\u001f]/g, "").slice(0, 80).trim();
  const title = short ? `Report: ${short}` : "Report from the app";
  const body = [
    `Sent from the app's Report a Bug form (#371). Report ID: \`${r.id}\``,
    "",
    "### What happened",
    "",
    block(r.whatHappened || "(nothing written)"),
    "",
    "| | |",
    "|---|---|",
    `| App | ${cell(r.appVersion)} (${cell(r.build)}) |`,
    `| macOS | ${cell(r.macOS)} |`,
    `| Pages | ${cell(r.pagesVersion)} |`,
    `| Last error | ${cell(r.lastError)} |`,
    `| Sent | ${cell(r.createdAt)} |`,
    `| Email | ${r.email ? "given (kept by the relay, not published)" : "none"} |`,
    "",
    "<details><summary>Diagnostics</summary>",
    "",
    block(r.diagnostics),
    "",
    "</details>",
  ].join("\n");
  return { title, body };
}

async function readBody(request) {
  const declared = Number(request.headers.get("content-length") ?? "0");
  if (declared > MAX_BODY) return { tooLarge: true };
  const buf = await request.arrayBuffer();
  if (buf.byteLength > MAX_BODY) return { tooLarge: true };
  return { text: new TextDecoder().decode(buf) };
}

export async function handle(request, env, deps = { fetch: (...a) => fetch(...a) }) {
  const url = new URL(request.url);
  if (url.pathname !== "/report") return json(404, { error: "not-found" });
  if (request.method !== "POST") return json(405, { error: "method" }, { allow: "POST" });

  const { tooLarge, text } = await readBody(request);
  if (tooLarge) return json(413, { error: "too-large" });
  let raw;
  try {
    raw = JSON.parse(text);
  } catch {
    return json(400, { error: "bad-report" });
  }
  const report = clean(raw);
  if (!report) return json(400, { error: "bad-report" });

  if (env.REPORT_LIMITER) {
    const { success } = await env.REPORT_LIMITER.limit({ key: report.installID });
    if (!success) return json(429, { error: "rate-limited" }, { "retry-after": "60" });
  }
  if (env.ALL_LIMITER) {
    const { success } = await env.ALL_LIMITER.limit({ key: "all" });
    if (!success) return json(429, { error: "rate-limited" }, { "retry-after": "60" });
  }

  if (!env.GITHUB_TOKEN || !env.GITHUB_REPO) return json(503, { error: "not-configured" });
  const api = (env.GITHUB_API || "https://api.github.com").replace(/\/$/, "");
  const labels = (env.LABELS || "bug,from-app").split(",").map((s) => s.trim()).filter(Boolean);
  const { title, body } = buildIssue(report);

  let res;
  try {
    res = await deps.fetch(`${api}/repos/${env.GITHUB_REPO}/issues`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "mathtype-revival-report-relay",
        "content-type": "application/json",
      },
      body: JSON.stringify({ title, body, labels }),
    });
  } catch {
    return json(502, { error: "upstream" });
  }
  if (res.status !== 201) {
    console.log(`github status ${res.status}`);
    return json(502, { error: "upstream" });
  }
  const { number } = await res.json();
  if (!Number.isInteger(number)) return json(502, { error: "upstream" });

  // The email stays private: only in the CONTACTS store, if one is bound.
  if (report.email && env.CONTACTS) {
    try {
      await env.CONTACTS.put(`report:${number}`, report.email, { expirationTtl: 180 * 24 * 3600 });
    } catch {
      // The issue is filed; a lost email does not fail the report.
    }
  }
  return json(201, { number });
}
