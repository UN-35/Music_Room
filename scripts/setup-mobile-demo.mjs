import { randomUUID } from "node:crypto";
import { chmod, mkdir, writeFile } from "node:fs/promises";

const api = process.env.API_URL || "http://127.0.0.1:3000";
const mailpit = process.env.MAILPIT_URL || "http://127.0.0.1:8025";
const output =
  process.env.MOBILE_DEMO_OUTPUT || "/tmp/music-room-mobile-demo.json";
const defineOutput =
  process.env.MOBILE_DEMO_DART_DEFINES ||
  "/tmp/music-room-mobile-demo-defines.json";
const mobileApi = process.env.MOBILE_APP_API_URL || api;
const mobileApiB = process.env.MOBILE_APP_API_B_URL || mobileApi;
const suffix = randomUUID().slice(0, 8);
const password = `Music-Room-${randomUUID()}!`;
const baseHeaders = {
  "content-type": "application/json",
  "x-installation-id": `mobile-demo-${suffix}`,
  "x-client-platform": "script",
  "x-client-device": "evaluation setup",
  "x-client-app-version": "demo",
};

async function json(path, options = {}) {
  const response = await fetch(`${api}${path}`, options);
  if (!response.ok) {
    throw new Error(
      `${options.method || "GET"} ${path}: HTTP ${response.status}`,
    );
  }
  return response.status === 204 ? null : response.json();
}

async function mailpitJson(path) {
  const response = await fetch(`${mailpit}${path}`);
  if (!response.ok) throw new Error(`Mailpit ${path}: HTTP ${response.status}`);
  return response.json();
}

async function verifyLatest(email, proof) {
  const messages = await mailpitJson("/api/v1/messages?limit=100");
  const summary = messages.messages.find((candidate) =>
    candidate.To?.some((recipient) => recipient.Address === email),
  );
  if (!summary) throw new Error(`Verification email not found for ${email}`);
  const message = await mailpitJson(`/api/v1/message/${summary.ID}`);
  const token = message.Text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
  if (!token) throw new Error(`Verification token not found for ${email}`);
  await json("/v1/auth/email/verify", {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ token, registrationProof: proof }),
  });
}

async function createUser(label) {
  const email = `${label}-${suffix}@example.test`;
  const registration = await json("/v1/auth/register", {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ email, password }),
  });
  await verifyLatest(email, registration.registrationProof);
  const login = await json("/v1/auth/login", {
    method: "POST",
    headers: baseHeaders,
    body: JSON.stringify({ email, password }),
  });
  return { email, id: login.user.id, token: login.accessToken };
}

function headers(user) {
  return { ...baseHeaders, authorization: `Bearer ${user.token}` };
}

const owner = await createUser("owner");
const collaborator = await createUser("collaborator");

await json(`/v1/friends/requests/${collaborator.id}`, {
  method: "POST",
  headers: headers(owner),
});
await json(`/v1/friends/requests/${owner.id}/accept`, {
  method: "POST",
  headers: headers(collaborator),
});

const connection = await json("/v1/providers/connections", {
  method: "POST",
  headers: headers(owner),
  body: JSON.stringify({ provider: "demo" }),
});
const devices = await json(
  `/v1/providers/connections/${connection.id}/devices/sync`,
  { method: "POST", headers: headers(owner) },
);
const tracks = await json("/v1/catalog/tracks/search?q=blue", {
  headers: headers(owner),
});
if (!devices[0]?.id || !tracks[0]?.id) {
  throw new Error(
    "DemoProvider did not return its deterministic device/catalog fixtures",
  );
}

const voteEvent = await json("/v1/vote-events", {
  method: "POST",
  headers: headers(owner),
  body: JSON.stringify({
    title: "Evaluator Track Vote",
    visibility: "public",
    votingPolicy: "everyone",
  }),
});
const playlist = await json("/v1/playlists", {
  method: "POST",
  headers: headers(owner),
  body: JSON.stringify({
    title: "Evaluator Playlist",
    description: "Prepared by the public evaluation setup script",
    visibility: "public",
    editPolicy: "everyone",
  }),
});
await json(`/v1/playlists/${playlist.id}/items`, {
  method: "POST",
  headers: headers(owner),
  body: JSON.stringify({
    canonicalTrackId: tracks[0].id,
    baseRevision: 0,
    clientMutationId: randomUUID(),
  }),
});
const grant = await json("/v1/control/grants", {
  method: "POST",
  headers: headers(owner),
  body: JSON.stringify({
    granteeUserId: collaborator.id,
    deviceId: devices[0].id,
    permissions: ["play", "pause", "resume", "stop", "next"],
  }),
});

const result = {
  api,
  owner: { email: owner.email, password },
  collaborator: { email: collaborator.email, password },
  resources: {
    voteEventId: voteEvent.id,
    playlistId: playlist.id,
    deviceId: devices[0].id,
    grantId: grant.id,
    canonicalTrackId: tracks[0].id,
  },
};
const directory = output.substring(0, output.lastIndexOf("/"));
if (directory) await mkdir(directory, { recursive: true });
await writeFile(output, `${JSON.stringify(result, null, 2)}\n`, {
  mode: 0o600,
});
await chmod(output, 0o600);
const dartDefines = {
  API_BASE_URL: mobileApi,
  LIVE_E2E_BACKEND_B_URL: mobileApiB,
  LIVE_E2E_OWNER_EMAIL: owner.email,
  LIVE_E2E_OWNER_PASSWORD: password,
  LIVE_E2E_COLLABORATOR_EMAIL: collaborator.email,
  LIVE_E2E_COLLABORATOR_PASSWORD: password,
  LIVE_E2E_VOTE_EVENT_ID: voteEvent.id,
  LIVE_E2E_PLAYLIST_ID: playlist.id,
  LIVE_E2E_DEVICE_ID: devices[0].id,
  LIVE_E2E_GRANT_ID: grant.id,
  LIVE_E2E_TRACK_ID: tracks[0].id,
};
const defineDirectory = defineOutput.substring(
  0,
  defineOutput.lastIndexOf("/"),
);
if (defineDirectory) await mkdir(defineDirectory, { recursive: true });
await writeFile(defineOutput, `${JSON.stringify(dartDefines, null, 2)}\n`, {
  mode: 0o600,
});
await chmod(defineOutput, 0o600);
console.log(
  `Prepared two verified evaluator accounts and DemoProvider fixtures.`,
);
console.log(`Credentials and resource IDs: ${output} (mode 0600)`);
console.log(`Ephemeral Flutter defines: ${defineOutput} (mode 0600)`);
