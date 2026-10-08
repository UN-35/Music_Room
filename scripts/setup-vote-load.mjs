import { mkdir, writeFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";

const api = process.env.API_URL || "http://127.0.0.1:3000";
const mailpit = process.env.MAILPIT_URL || "http://127.0.0.1:8025";
const out = process.env.VOTE_LOAD_ENV || "/tmp/music-room-vote-load.env";
const password = `Load-${randomUUID()}-Password!`;
const headers = { "content-type": "application/json", "x-installation-id": `load-${randomUUID()}`, "x-client-platform": "script", "x-client-device": "load", "x-client-app-version": "test" };

async function json(url, options = {}) {
  const response = await fetch(url, options);
  if (!response.ok) throw new Error(`${options.method || "GET"} ${url}: ${response.status}`);
  return response.json();
}
async function verifyLatest(email, proof) {
  const messages = await json(`${mailpit}/api/v1/messages?limit=100`);
  const summary = messages.messages.find((candidate) => candidate.To?.some((to) => to.Address === email));
  if (!summary) throw new Error(`Mailpit message not found for ${email}`);
  const message = await json(`${mailpit}/api/v1/message/${summary.ID}`);
  const token = message.Text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
  if (!token) throw new Error("Mailpit verification token not found");
  await json(`${api}/v1/auth/email/verify`, { method: "POST", headers, body: JSON.stringify({ token, registrationProof: proof }) });
}
const users = [];
for (let i = 0; i < Number(process.env.VOTE_LOAD_USERS || 10); i += 1) {
  const email = `load-${randomUUID()}@example.test`;
  const registration = await json(`${api}/v1/auth/register`, { method: "POST", headers, body: JSON.stringify({ email, password }) });
  await verifyLatest(email, registration.registrationProof);
  const login = await json(`${api}/v1/auth/login`, { method: "POST", headers, body: JSON.stringify({ email, password }) });
  users.push(login.accessToken);
}
const tracks = await json(`${api}/v1/catalog/tracks/search?q=blue`, { headers: { ...headers, authorization: `Bearer ${users[0]}` } });
const event = await json(`${api}/v1/vote-events`, { method: "POST", headers: { ...headers, authorization: `Bearer ${users[0]}` }, body: JSON.stringify({ title: `Load ${randomUUID()}` }) });
await mkdir(out.substring(0, out.lastIndexOf("/")), { recursive: true });
await writeFile(out, `export ACCESS_TOKENS=${users.join(",")}\nexport EVENT_ID=${event.id}\nexport TRACK_ID=${tracks[0].id}\n`, { mode: 0o600 });
console.log(`Wrote temporary load setup to ${out}`);
