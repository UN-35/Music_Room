import { randomUUID } from "node:crypto";
import { mkdir, writeFile } from "node:fs/promises";

const api = process.env.API_URL || "http://127.0.0.1:3000";
const mailpit = process.env.MAILPIT_URL || "http://127.0.0.1:8025";
const out =
  process.env.PLAYLIST_LOAD_ENV || "/tmp/music-room-playlist-load.env";
const userCount = Number(process.env.PLAYLIST_LOAD_USERS || 10);
const password = `Load-${randomUUID()}-Password!`;
const headers = {
  "content-type": "application/json",
  "x-installation-id": `playlist-load-${randomUUID()}`,
  "x-client-platform": "script",
  "x-client-device": "load",
  "x-client-app-version": "test",
};

async function json(url, options = {}) {
  const response = await fetch(url, options);
  if (!response.ok) {
    throw new Error(`${options.method || "GET"} ${url}: ${response.status}`);
  }
  return response.json();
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
    headers,
    body: JSON.stringify({ token, registrationProof: proof }),
  });
}

if (!Number.isInteger(userCount) || userCount < 2) {
  throw new Error("PLAYLIST_LOAD_USERS must be an integer of at least 2");
}

const users = [];
for (let i = 0; i < userCount; i += 1) {
  const email = `playlist-load-${randomUUID()}@example.test`;
  const registration = await json(`${api}/v1/auth/register`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email, password }),
  });
  await verifyLatest(email, registration.registrationProof);
  const login = await json(`${api}/v1/auth/login`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email, password }),
  });
  users.push(login.accessToken);
}

const ownerHeaders = {
  ...headers,
  authorization: `Bearer ${users[0]}`,
};
const tracks = await json(`${api}/v1/catalog/tracks/search?q=blue`, {
  headers: ownerHeaders,
});
if (!tracks[0]?.id) throw new Error("DemoProvider returned no load-test track");

const playlist = await json(`${api}/v1/playlists`, {
  method: "POST",
  headers: ownerHeaders,
  body: JSON.stringify({
    title: `Playlist load ${randomUUID()}`,
    visibility: "public",
    editPolicy: "everyone",
  }),
});

for (let revision = 0; revision < 4; revision += 1) {
  await json(`${api}/v1/playlists/${playlist.id}/items`, {
    method: "POST",
    headers: ownerHeaders,
    body: JSON.stringify({
      canonicalTrackId: tracks[0].id,
      baseRevision: revision,
      clientMutationId: randomUUID(),
    }),
  });
}

const directory = out.substring(0, out.lastIndexOf("/"));
if (directory) await mkdir(directory, { recursive: true });
await writeFile(
  out,
  `export ACCESS_TOKENS=${users.join(",")}\nexport PLAYLIST_ID=${playlist.id}\n`,
  { mode: 0o600 },
);
console.log(`Wrote temporary playlist load setup to ${out}`);
