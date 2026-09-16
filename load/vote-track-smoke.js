import http from "k6/http";
import { check, sleep } from "k6";

const base = __ENV.API_URL || "http://127.0.0.1:3000";
const tokens = (__ENV.ACCESS_TOKENS || __ENV.ACCESS_TOKEN || "").split(",").filter(Boolean);
const eventId = __ENV.EVENT_ID;
const trackId = __ENV.TRACK_ID;

export const options = {
  vus: Number(__ENV.VUS || 5),
  duration: __ENV.DURATION || "10s",
  thresholds: { http_req_failed: ["rate<0.01"], http_req_duration: ["p(95)<1000"] },
};

export default function () {
  if (!tokens.length || !eventId || !trackId) throw new Error("ACCESS_TOKENS, EVENT_ID and TRACK_ID are required");
  const token = tokens[(__VU - 1) % tokens.length];
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  const queue = http.get(`${base}/v1/vote-events/${eventId}/queue`, { headers });
  check(queue, { "queue is authorized": (r) => r.status === 200 });
  const suggestion = http.post(`${base}/v1/vote-events/${eventId}/suggestions`, JSON.stringify({ canonicalTrackId: trackId }), { headers });
  check(suggestion, { "suggestion accepted or idempotent": (r) => r.status === 201 || r.status === 200 || r.status === 409 });
  if (suggestion.status === 201 || suggestion.status === 200) {
    const suggestionId = suggestion.json("id");
    if (suggestionId) {
      const vote = http.post(`${base}/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`, "{}", { headers });
      check(vote, { "vote accepted or idempotent": (r) => r.status === 200 || r.status === 409 });
    }
  }
  const ranking = http.get(`${base}/v1/vote-events/${eventId}/queue`, { headers });
  check(ranking, { "ranking read succeeds": (r) => r.status === 200 });
  sleep(1);
}
