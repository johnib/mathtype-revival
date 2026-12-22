// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// A fake GitHub issues API for the local `wrangler dev` check: it answers 201 with a number
// and prints what it got. No real issue is created. Usage: node test/fake-github.mjs 8788
import { createServer } from "node:http";
let next = 1000;
const port = Number(process.argv[2] ?? 8788);
createServer((req, res) => {
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", () => {
    const n = next++;
    console.log(JSON.stringify({ method: req.method, url: req.url, auth: req.headers.authorization, body: JSON.parse(body || "{}") }));
    res.writeHead(201, { "content-type": "application/json" });
    res.end(JSON.stringify({ number: n }));
  });
}).listen(port, "127.0.0.1", () => console.log(`fake github on ${port}`));
