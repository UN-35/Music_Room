import { randomUUID } from "node:crypto";
import { mkdir, writeFile } from "node:fs/promises";

const api = process.env.API_URL || "http://127.0.0.1:3000";
const mailpit = process.env.MAILPIT_URL || "http://127.0.0.1:8025";
const out = process.env.CONTROL_LOAD_ENV || "/tmp/music-room-control-load.env";
const password = `Load-${randomUUID()}-Password!`;
const baseHeaders = {
  "content-type": "application/json",
  "x-installation-id": `control-load-${randomUUID()}`,
  "x-client-platform": "script",
  "x-client-device": "load",
  "x-client-app-version": "test",
};

async function json(url, options = {}) {
  const response = await fetch(url, options);
  if (!response.ok) {
    throw new Error(`${options.method || "GET"} ${url}: ${response.status}`);
  }
  return response.status === 204 ? null : response.json();
}

async function verifyLatest(email, proof) {
  const messages = await json(`${mailpit}/api/v1/messages?limit=100`);
  const summary = messages.messages.find((candidate) =>
    candidate.To?.some((to) => to.Address === email),
  );
  if (!summary) throw new Error(`Mailpit message not found for ${email}`);
  const message = await json(`${mailpit}/api/v1/message/${summary.ID}`);
  const token = message.Text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
  if (!token) throw new Error("Mailpit verification token not found");
  await json(`${api}/v1/auth/email/verify`, {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ token, registrationProof: proof }),
  });
}

async function user() {
  const email = `control-load-${randomUUID()}@example.test`;
  const registration = await json(`${api}/v1/auth/register`, {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ email, password }),
  });
  await verifyLatest(email, registration.registrationProof);
  const login = await json(`${api}/v1/auth/login`, {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ email, password }),
  });
  return { id: login.user.id, token: login.accessToken };
}

function headers(user) {
  return { ...baseHeaders, authorization: `Bearer ${user.token}` };
}

async function connectDevice(owner, index) {
  const connection = await json(`${api}/v1/providers/connections`, {
    method: "POST",
    headers: headers(owner),
    body: JSON.stringify({ provider: "demo" }),
  });
  const devices = await json(
    `${api}/v1/providers/connections/${connection.id}/devices/sync`,
    { method: "POST", headers: headers(owner) },
  );
  if (!devices[index]?.id) throw new Error("DemoProvider load device missing");
  return devices[index].id;
}

async function makeFriends(owner, grantee) {
  await json(`${api}/v1/friends/requests/${grantee.id}`, {
    method: "POST",
    headers: headers(owner),
  });
  await json(`${api}/v1/friends/requests/${owner.id}/accept`, {
    method: "POST",
    headers: headers(grantee),
  });
}

const ownerA = await user();
const grantee = await user();
const ownerB = await user();
const unauthorized = await user();
await makeFriends(ownerA, grantee);
const deviceA = await connectDevice(ownerA, 0);
const deviceB = await connectDevice(ownerB, 1);
const grant = await json(`${api}/v1/control/grants`, {
  method: "POST",
  headers: headers(ownerA),
  body: JSON.stringify({
    granteeUserId: grantee.id,
    deviceId: deviceA,
    permissions: ["pause", "resume", "next"],
  }),
});

const actors = [
  { token: ownerA.token, deviceId: deviceA },
  { token: grantee.token, deviceId: deviceA, grantId: grant.id },
  { token: ownerB.token, deviceId: deviceB },
];
const directory = out.substring(0, out.lastIndexOf("/"));
if (directory) await mkdir(directory, { recursive: true });
await writeFile(
  out,
  `export CONTROL_ACTORS_JSON='${JSON.stringify(actors)}'\nexport UNAUTHORIZED_TOKEN=${unauthorized.token}\n`,
  { mode: 0o600 },
);
console.log(`Wrote temporary control load setup to ${out}`);
