import http from "k6/http";
import { check, sleep } from "k6";
import { Counter } from "k6/metrics";

const base = __ENV.API_URL || "http://127.0.0.1:3000";
const actors = JSON.parse(__ENV.CONTROL_ACTORS_JSON || "[]");
const unauthorizedToken = __ENV.UNAUTHORIZED_TOKEN || "";
const independent = new Counter("control_independent_device_accepts");
const idempotent = new Counter("control_idempotent_retries");
const serialized = new Counter("control_ordered_sequence_pairs");

http.setResponseCallback(http.expectedStatuses(202, 403, 409));

export const options = {
  scenarios: {
    control_contention: {
      executor: "constant-vus",
      vus: Number(__ENV.VUS || 6),
      duration: __ENV.DURATION || "10s",
    },
  },
  thresholds: {
    http_req_failed: ["rate==0"],
    checks: ["rate==1"],
    http_req_duration: ["p(95)<1500"],
    control_independent_device_accepts: ["count>0"],
    control_idempotent_retries: ["count>0"],
    control_ordered_sequence_pairs: ["count>0"],
  },
};

function uuid() {
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (value) => {
    const random = Math.floor(Math.random() * 16);
    const digit = value === "x" ? random : (random & 0x3) | 0x8;
    return digit.toString(16);
  });
}

function request(actor, mutationId, type = "pause") {
  return {
    method: "POST",
    url: `${base}/v1/control/devices/${actor.deviceId}/commands`,
    body: JSON.stringify({
      clientMutationId: mutationId,
      type,
      ...(actor.grantId ? { grantId: actor.grantId } : {}),
    }),
    params: {
      headers: {
        Authorization: `Bearer ${actor.token}`,
        "Content-Type": "application/json",
        "x-installation-id": `control-load-${__VU}`,
        "x-client-platform": "k6",
        "x-client-device": "load",
        "x-client-app-version": "test",
      },
    },
  };
}

export default function () {
  if (actors.length < 3 || !unauthorizedToken) {
    throw new Error("CONTROL_ACTORS_JSON and UNAUTHORIZED_TOKEN are required");
  }
  const actor = actors[(__VU - 1) % actors.length];
  const firstMutation = uuid();
  const secondMutation = uuid();
  const pair = http.batch([
    request(actor, firstMutation, "pause"),
    request(actor, secondMutation, "resume"),
  ]);
  check(pair, {
    "same-device commands receive unique ordered sequences": (responses) => {
      if (responses.some((response) => response.status !== 202)) return false;
      const first = responses[0].json();
      const second = responses[1].json();
      const ok =
        first.id !== second.id &&
        Number.isInteger(first.sequence) &&
        Number.isInteger(second.sequence) &&
        first.sequence !== second.sequence;
      if (ok) serialized.add(1);
      return ok;
    },
  });

  const retry = http.post(
    request(actor, firstMutation, "pause").url,
    request(actor, firstMutation, "pause").body,
    request(actor, firstMutation, "pause").params,
  );
  check(retry, {
    "idempotent retry returns the same accepted command": (response) => {
      const ok = response.status === 202 && response.json("id") === pair[0].json("id");
      if (ok) idempotent.add(1);
      return ok;
    },
  });

  const other = actors.find((candidate) => candidate.deviceId !== actor.deviceId);
  if (other) {
    const crossDevice = http.batch([
      request(actor, uuid(), "pause"),
      request(other, uuid(), "pause"),
    ]);
    check(crossDevice, {
      "different devices accept independently": (responses) => {
        const ok = responses.every((response) => response.status === 202);
        if (ok) independent.add(1);
        return ok;
      },
    });
  }

  const unauthorized = http.post(
    `${base}/v1/control/devices/${actor.deviceId}/commands`,
    JSON.stringify({ clientMutationId: uuid(), type: "pause" }),
    {
      headers: {
        Authorization: `Bearer ${unauthorizedToken}`,
        "Content-Type": "application/json",
      },
    },
  );
  check(unauthorized, {
    "unauthorized command is classified": (response) =>
      response.status === 403 && response.json("code") === "CONTROL_COMMAND_DENIED",
  });

  const conflict = http.post(
    request(actor, firstMutation, "next").url,
    request(actor, firstMutation, "next").body,
    request(actor, firstMutation, "next").params,
  );
  check(conflict, {
    "mutation reuse conflict is classified": (response) =>
      response.status === 409 &&
      response.json("code") === "CONTROL_MUTATION_ID_REUSED",
  });
  sleep(0.1);
}
