// Mixed three-service capacity test (subject V.7). Each virtual user is one mobile
// user with its own account and session: it keeps a Socket.IO connection to its Track
// Vote room open, browses, and then votes, edits a shared playlist, or controls a
// device, with human think time in between. Expected collaboration conflicts (stale
// playlist revisions) are counted separately from failures.
//
//   PROFILE=step|sustained|spike|soak|smoke  TARGET_VUS=<n>  CAPACITY_FIXTURE=<json>
//   k6 run load/capacity-mixed.js
import http from "k6/http";
import ws from "k6/ws";
import { check, sleep } from "k6";
import { SharedArray } from "k6/data";
import { Counter, Rate, Trend } from "k6/metrics";

// Parse the fixture once and share it read-only across VUs: parsing it per VU costs
// gigabytes at a few thousand VUs on the same host as the API.
const fixturePath = __ENV.CAPACITY_FIXTURE || "/tmp/music-room-capacity.json";
const users = new SharedArray("users", () => JSON.parse(open(fixturePath)).users);
const rooms = new SharedArray("rooms", () => JSON.parse(open(fixturePath)).rooms);
const trackIds = new SharedArray("tracks", () => JSON.parse(open(fixturePath)).trackIds);
const base = __ENV.API_URL || new SharedArray("api", () => [JSON.parse(open(fixturePath)).api])[0];
const wsBase = base.replace(/^http/, "ws");
const profile = __ENV.PROFILE || "smoke";
const target = Number(__ENV.TARGET_VUS || 100);

const unexpected = new Rate("unexpected_failures");
const conflicts = new Counter("expected_playlist_conflicts");
const voteLatency = new Trend("service_vote_ms", true);
const playlistLatency = new Trend("service_playlist_ms", true);
const controlLatency = new Trend("service_control_ms", true);
const readLatency = new Trend("service_read_ms", true);
const socketJoined = new Rate("socket_join_success");
const socketEvents = new Counter("socket_events_received");

http.setResponseCallback(http.expectedStatuses(200, 201, 202, 409));

const profiles = {
  smoke: [{ duration: "30s", target: Math.min(target, 10) }, { duration: "30s", target: Math.min(target, 10) }],
  // Step up to find where the SLO breaks: 2 minutes per step, 10% of target per step.
  step: Array.from({ length: 10 }, (_, i) => [
    { duration: "30s", target: Math.round((target * (i + 1)) / 10) },
    { duration: "90s", target: Math.round((target * (i + 1)) / 10) },
  ]).flat(),
  sustained: [{ duration: "2m", target }, { duration: "10m", target }, { duration: "1m", target: 0 }],
  spike: [
    { duration: "1m", target: Math.round(target / 2) },
    { duration: "15s", target: target * 2 },
    { duration: "2m", target: target * 2 },
    { duration: "15s", target: Math.round(target / 2) },
    { duration: "2m", target: Math.round(target / 2) },
  ],
  soak: [{ duration: "2m", target }, { duration: __ENV.SOAK_DURATION || "45m", target }, { duration: "1m", target: 0 }],
};
if (!profiles[profile]) throw new Error(`Unknown PROFILE ${profile}`);

// SLO: what a phone user perceives as responsive, with near-zero real errors.
export const options = {
  scenarios: {
    mobile_users: {
      executor: "ramping-vus",
      startVUs: 0,
      stages: profiles[profile],
      gracefulRampDown: "20s",
    },
  },
  thresholds: {
    unexpected_failures: ["rate<0.01"],
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<500", "p(99)<1500"],
    service_vote_ms: ["p(95)<500"],
    service_playlist_ms: ["p(95)<500"],
    service_control_ms: ["p(95)<500"],
    socket_join_success: ["rate>0.99"],
  },
  summaryTrendStats: ["avg", "med", "p(90)", "p(95)", "p(99)", "max"],
};

function uuid() {
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (value) => {
    const random = Math.floor(Math.random() * 16);
    return (value === "x" ? random : (random & 0x3) | 0x8).toString(16);
  });
}

function think(min = 1, max = 3) {
  sleep(min + Math.random() * (max - min));
}

function headers(user) {
  return {
    headers: {
      Authorization: `Bearer ${user.token}`,
      "Content-Type": "application/json",
      "x-installation-id": user.installation,
      "x-client-platform": "k6",
      "x-client-device": "capacity",
      "x-client-app-version": "load",
    },
  };
}

function record(response, trend, ok) {
  trend.add(response.timings.duration);
  unexpected.add(!ok);
  return ok;
}

// One long-lived realtime connection per virtual user, like an open app.
function openRealtime(user, room) {
  const url = `${wsBase}/socket.io/?EIO=4&transport=websocket`;
  ws.connect(url, {}, (socket) => {
    let joined = false;
    socket.on("message", (message) => {
      if (message.startsWith("0")) {
        socket.send(`40/events,${JSON.stringify({ accessToken: user.token })}`);
      } else if (message.startsWith("40/events")) {
        socket.send(`42/events,0${JSON.stringify(["join_event", { eventId: room.eventId }])}`);
      } else if (message.startsWith("43/events,0")) {
        joined = message.includes('"joined":true');
        socketJoined.add(joined);
      } else if (message === "2") {
        socket.send("3");
      } else if (message.startsWith("42/events")) {
        socketEvents.add(1);
      } else if (message.startsWith("44/events")) {
        socketJoined.add(false);
        socket.close();
      }
    });
    // Keep the connection for this iteration's lifetime, as a foreground app would.
    socket.setTimeout(() => socket.close(), 20_000 + Math.random() * 10_000);
    socket.on("close", () => {
      if (!joined) socketJoined.add(false);
    });
  });
}

function browse(user, room) {
  const queue = http.get(`${base}/v1/vote-events/${room.eventId}/queue`, headers(user));
  record(queue, readLatency, check(queue, { "queue read": (r) => r.status === 200 }));
  return queue;
}

function vote(user, room) {
  const trackId = trackIds[Math.floor(Math.random() * trackIds.length)];
  const suggestion = http.post(
    `${base}/v1/vote-events/${room.eventId}/suggestions`,
    JSON.stringify({ canonicalTrackId: trackId }),
    headers(user),
  );
  const suggested = record(
    suggestion,
    voteLatency,
    check(suggestion, { "suggestion accepted": (r) => r.status === 201 || r.status === 200 }),
  );
  if (!suggested) return;
  think(0.5, 1.5);
  const voted = http.post(
    `${base}/v1/vote-events/${room.eventId}/suggestions/${suggestion.json("id")}/votes`,
    "{}",
    headers(user),
  );
  record(voted, voteLatency, check(voted, { "vote counted": (r) => r.status === 200 || r.status === 201 }));
}

function editPlaylist(user, room) {
  const snapshot = http.get(`${base}/v1/playlists/${room.playlistId}`, headers(user));
  if (!record(snapshot, readLatency, check(snapshot, { "playlist read": (r) => r.status === 200 }))) return;
  const body = snapshot.json();
  if (!Array.isArray(body.items) || body.items.length < 2) return;
  think(0.5, 2);
  const index = Math.floor(Math.random() * body.items.length);
  const moved = http.post(
    `${base}/v1/playlists/${room.playlistId}/items/${body.items[index].id}/move`,
    JSON.stringify({
      baseRevision: body.currentRevision,
      clientMutationId: uuid(),
      position: (index + 1) % body.items.length,
    }),
    headers(user),
  );
  record(
    moved,
    playlistLatency,
    check(moved, {
      "move committed or explicit conflict": (r) => {
        if (r.status === 200) return true;
        if (r.status === 409 && r.json("code") === "PLAYLIST_REVISION_CONFLICT") {
          conflicts.add(1);
          return true;
        }
        return false;
      },
    }),
  );
}

function control(user) {
  if (!user.control) return;
  const type = ["pause", "resume", "next"][Math.floor(Math.random() * 3)];
  const command = http.post(
    `${base}/v1/control/devices/${user.control.deviceId}/commands`,
    JSON.stringify({
      clientMutationId: uuid(),
      type,
      ...(user.control.grantId ? { grantId: user.control.grantId } : {}),
    }),
    headers(user),
  );
  record(command, controlLatency, check(command, { "command accepted": (r) => r.status === 202 }));
}

function telemetry(user) {
  const sent = http.post(
    `${base}/v1/telemetry/events`,
    JSON.stringify({
      events: [
        { type: "screen_view", name: "home", occurredAt: new Date().toISOString() },
        { type: "lifecycle", name: "app.resumed", occurredAt: new Date().toISOString() },
      ],
    }),
    headers(user),
  );
  record(sent, readLatency, check(sent, { "telemetry accepted": (r) => r.status === 202 }));
}

export default function () {
  const user = users[(__VU - 1) % users.length];
  const room = rooms[user.room];
  if (__ITER === 0) telemetry(user);
  // Session-shaped iteration: open the realtime room, browse, act, think.
  browse(user, room);
  think();
  const roll = Math.random();
  if (roll < 0.4) vote(user, room);
  else if (roll < 0.75) editPlaylist(user, room);
  else control(user);
  think();
  if (Math.random() < 0.3) openRealtime(user, room);
}

export function handleSummary(data) {
  const out = __ENV.SUMMARY_OUT;
  return {
    stdout: textSummary(data),
    ...(out ? { [out]: JSON.stringify({ profile, target, data }, null, 2) } : {}),
  };
}

function textSummary(data) {
  const m = data.metrics;
  const v = (name, stat) => (m[name] && m[name].values[stat] !== undefined ? m[name].values[stat] : NaN);
  const ms = (n) => `${Math.round(n)} ms`;
  const lines = [
    `\nMusic Room capacity — profile=${profile} target=${target} VUs (peak ${v("vus_max", "value")})`,
    `  requests: ${v("http_reqs", "count")} (${v("http_reqs", "rate").toFixed(1)}/s)`,
    `  http p95/p99: ${ms(v("http_req_duration", "p(95)"))} / ${ms(v("http_req_duration", "p(99)"))}`,
    `  vote p95: ${ms(v("service_vote_ms", "p(95)"))}  playlist p95: ${ms(v("service_playlist_ms", "p(95)"))}  control p95: ${ms(v("service_control_ms", "p(95)"))}`,
    `  unexpected failure rate: ${(v("unexpected_failures", "rate") * 100).toFixed(3)}%`,
    `  expected playlist conflicts: ${v("expected_playlist_conflicts", "count") || 0}`,
    `  socket join success: ${(v("socket_join_success", "rate") * 100).toFixed(2)}%  realtime events received: ${v("socket_events_received", "count") || 0}`,
    `  thresholds: ${Object.entries(m).filter(([, x]) => x.thresholds).every(([, x]) => Object.values(x.thresholds).every((t) => t.ok)) ? "PASS" : "FAIL"}`,
  ];
  return `${lines.join("\n")}\n`;
}
