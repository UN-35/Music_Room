import http from "k6/http";
import { check, sleep } from "k6";
import { Counter } from "k6/metrics";

const base = __ENV.API_URL || "http://127.0.0.1:3000";
const tokens = (__ENV.ACCESS_TOKENS || __ENV.ACCESS_TOKEN || "")
  .split(",")
  .filter(Boolean);
const playlistId = __ENV.PLAYLIST_ID;
const committed = new Counter("playlist_mutations_committed");
const conflicts = new Counter("playlist_revision_conflicts");

http.setResponseCallback(http.expectedStatuses(200, 409));

export const options = {
  vus: Number(__ENV.VUS || 10),
  duration: __ENV.DURATION || "10s",
  thresholds: {
    http_req_failed: ["rate==0"],
    checks: ["rate==1"],
    http_req_duration: ["p(95)<1000"],
    playlist_mutations_committed: ["count>0"],
    playlist_revision_conflicts: ["count>0"],
  },
};

function mutationId() {
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (value) => {
    const random = Math.floor(Math.random() * 16);
    const digit = value === "x" ? random : (random & 0x3) | 0x8;
    return digit.toString(16);
  });
}

function ordered(snapshot) {
  if (!Array.isArray(snapshot.items) || snapshot.items.length < 2) return false;
  return snapshot.items.every((item, index) => item.position === index);
}

export default function () {
  if (!tokens.length || !playlistId) {
    throw new Error("ACCESS_TOKENS and PLAYLIST_ID are required");
  }
  const token = tokens[(__VU - 1) % tokens.length];
  const headers = {
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  const before = http.get(`${base}/v1/playlists/${playlistId}`, { headers });
  const beforeOk = check(before, {
    "playlist snapshot is ordered": (response) =>
      response.status === 200 && ordered(response.json()),
  });
  if (!beforeOk) return;

  const snapshot = before.json();
  const index = (__VU + __ITER) % snapshot.items.length;
  const target = (index + 1) % snapshot.items.length;
  const moved = http.post(
    `${base}/v1/playlists/${playlistId}/items/${snapshot.items[index].id}/move`,
    JSON.stringify({
      baseRevision: snapshot.currentRevision,
      clientMutationId: mutationId(),
      position: target,
    }),
    { headers },
  );
  check(moved, {
    "move commits or reports an explicit revision conflict": (response) => {
      if (response.status === 200) {
        committed.add(1);
        return response.json("revision") === snapshot.currentRevision + 1;
      }
      if (response.status === 409) {
        conflicts.add(1);
        return response.json("code") === "PLAYLIST_REVISION_CONFLICT";
      }
      return false;
    },
  });

  const after = http.get(`${base}/v1/playlists/${playlistId}`, { headers });
  check(after, {
    "playlist remains ordered after contention": (response) =>
      response.status === 200 && ordered(response.json()),
  });
  sleep(0.2);
}
