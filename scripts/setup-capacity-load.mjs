// Prepares fixtures for load/capacity-mixed.js through the public API only:
// CAPACITY_USERS verified users, paired as accepted friends; each pair's first user
// owns a DemoProvider device and grants the friend control of it; shared public
// Track Vote events and collaborative playlists. Writes a 0600 JSON fixture that
// contains temporary bearer tokens, so keep it outside the repository.
import { randomUUID } from "node:crypto";
import { writeFile } from "node:fs/promises";

const api = process.env.API_URL || "http://127.0.0.1:3000";
const mailpit = process.env.MAILPIT_URL || "http://127.0.0.1:8025";
const output = process.env.CAPACITY_FIXTURE || "/tmp/music-room-capacity.json";
const userCount = Number(process.env.CAPACITY_USERS || 200);
const usersPerRoom = Number(process.env.CAPACITY_USERS_PER_ROOM || 25);
const concurrency = Number(process.env.CAPACITY_SETUP_CONCURRENCY || 8);
const runId = randomUUID().slice(0, 8);
const password = `Capacity-${randomUUID()}!`;

if (!Number.isInteger(userCount) || userCount < 2 || userCount % 2 !== 0) {
  throw new Error("CAPACITY_USERS must be an even integer of at least 2");
}

const baseHeaders = {
  "content-type": "application/json",
  "x-client-platform": "script",
  "x-client-device": "capacity setup",
  "x-client-app-version": "load",
};

async function call(path, { token, method = "GET", body, installation } = {}) {
  const response = await fetch(`${api}${path}`, {
    method,
    headers: {
      ...baseHeaders,
      "x-installation-id": installation ?? `capacity-setup-${runId}`,
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  if (!response.ok) {
    throw new Error(`${method} ${path}: HTTP ${response.status} ${await response.text()}`);
  }
  return response.status === 204 ? null : response.json();
}

async function inboxToken(email) {
  for (let attempt = 0; attempt < 20; attempt += 1) {
    const list = await (await fetch(`${mailpit}/api/v1/messages?limit=500`)).json();
    const summary = list.messages.find((m) => m.To?.some((to) => to.Address === email));
    if (summary) {
      const message = await (await fetch(`${mailpit}/api/v1/message/${summary.ID}`)).json();
      const token = message.Text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
      if (token) return token;
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  throw new Error(`Verification email not found for ${email}`);
}

async function createUser(index) {
  const email = `capacity-${runId}-${index}@example.test`;
  const installation = `capacity-${runId}-${index}`;
  const registration = await call("/v1/auth/register", {
    method: "POST",
    body: { email, password },
    installation,
  });
  await call("/v1/auth/email/verify", {
    method: "POST",
    body: {
      token: await inboxToken(email),
      registrationProof: registration.registrationProof,
    },
    installation,
  });
  const login = await call("/v1/auth/login", {
    method: "POST",
    body: { email, password },
    installation,
  });
  return { index, id: login.user.id, token: login.accessToken, installation };
}

async function pool(items, worker) {
  const results = new Array(items.length);
  let next = 0;
  await Promise.all(
    Array.from({ length: Math.min(concurrency, items.length) }, async () => {
      while (next < items.length) {
        const position = next++;
        results[position] = await worker(items[position], position);
      }
    }),
  );
  return results;
}

const started = Date.now();
const users = await pool(
  Array.from({ length: userCount }, (_, i) => i),
  async (index) => {
    const user = await createUser(index);
    if ((index + 1) % 25 === 0) console.log(`  ${index + 1}/${userCount} users ready`);
    return user;
  },
);

const tracks = [];
for (const query of ["blue", "static", "signal", "night"]) {
  const found = await call(`/v1/catalog/tracks/search?q=${query}`, { token: users[0].token });
  for (const track of found) if (!tracks.some((t) => t.id === track.id)) tracks.push(track);
}
if (tracks.length < 3) throw new Error("DemoProvider returned too few catalog tracks");

// Pair users (owner, friend): friendship, device, and a control grant per pair.
await pool(
  Array.from({ length: userCount / 2 }, (_, pair) => pair),
  async (pair) => {
    const owner = users[pair * 2];
    const friend = users[pair * 2 + 1];
    await call(`/v1/friends/requests/${friend.id}`, { token: owner.token, method: "POST" });
    await call(`/v1/friends/requests/${owner.id}/accept`, { token: friend.token, method: "POST" });
    const connection = await call("/v1/providers/connections", {
      token: owner.token,
      method: "POST",
      body: { provider: "demo" },
    });
    const devices = await call(`/v1/providers/connections/${connection.id}/devices/sync`, {
      token: owner.token,
      method: "POST",
    });
    const grant = await call("/v1/control/grants", {
      token: owner.token,
      method: "POST",
      body: {
        granteeUserId: friend.id,
        deviceId: devices[0].id,
        permissions: ["play", "pause", "resume", "stop", "next"],
      },
    });
    owner.control = { deviceId: devices[0].id };
    friend.control = { deviceId: devices[0].id, grantId: grant.id };
  },
);

// Shared rooms: one public event and one collaborative playlist per usersPerRoom users.
const roomCount = Math.max(1, Math.ceil(userCount / usersPerRoom));
const rooms = await pool(
  Array.from({ length: roomCount }, (_, room) => room),
  async (room) => {
    const host = users[room * usersPerRoom] ?? users[0];
    const event = await call("/v1/vote-events", {
      token: host.token,
      method: "POST",
      body: { title: `Capacity event ${runId}-${room}`, visibility: "public", votingPolicy: "everyone" },
    });
    const playlist = await call("/v1/playlists", {
      token: host.token,
      method: "POST",
      body: {
        title: `Capacity playlist ${runId}-${room}`,
        visibility: "public",
        editPolicy: "everyone",
      },
    });
    let revision = 0;
    for (const track of tracks) {
      const added = await call(`/v1/playlists/${playlist.id}/items`, {
        token: host.token,
        method: "POST",
        body: { canonicalTrackId: track.id, baseRevision: revision, clientMutationId: randomUUID() },
      });
      revision = added.revision;
    }
    return { eventId: event.id, playlistId: playlist.id };
  },
);

const fixture = {
  api,
  runId,
  createdAt: new Date().toISOString(),
  trackIds: tracks.map((track) => track.id),
  rooms,
  users: users.map((user) => ({
    token: user.token,
    installation: user.installation,
    room: Math.floor(user.index / usersPerRoom) % roomCount,
    control: user.control,
  })),
};
await writeFile(output, `${JSON.stringify(fixture)}\n`, { mode: 0o600 });
console.log(
  `Prepared ${userCount} users, ${roomCount} rooms, ${userCount / 2} delegated devices in ` +
    `${Math.round((Date.now() - started) / 1000)}s -> ${output} (mode 0600, contains tokens)`,
);
