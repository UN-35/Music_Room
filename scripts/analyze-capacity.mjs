// Splits a k6 CSV time series (k6 run --out csv=file.csv.gz) into fixed windows and
// reports, per window: concurrent users, throughput, latency percentiles, unexpected
// failures, and realtime join success, plus the API/PostgreSQL CPU from the resource
// sampler. The last window that meets every SLO is the supported capacity.
//
//   node scripts/analyze-capacity.mjs <metrics.csv.gz> [resources.csv] [windowSeconds]
import { createReadStream, readFileSync, existsSync } from "node:fs";
import { createGunzip } from "node:zlib";
import { createInterface } from "node:readline";

const [file, resourcesFile, windowArg] = process.argv.slice(2);
if (!file) throw new Error("usage: analyze-capacity.mjs <metrics.csv.gz> [resources.csv] [windowSeconds]");
const windowSeconds = Number(windowArg || 120);
const SLO = { p95: 500, p99: 1500, failures: 0.01, sockets: 0.99 };

const stream = file.endsWith(".gz") ? createReadStream(file).pipe(createGunzip()) : createReadStream(file);
const lines = createInterface({ input: stream, crlfDelay: Infinity });
let header;
let start;
const windows = new Map();
const bucket = (ts) => {
  const key = Math.floor((ts - start) / windowSeconds);
  if (!windows.has(key)) {
    windows.set(key, { durations: [], unexpected: [0, 0], sockets: [0, 0], vus: 0, requests: 0, conflicts: 0 });
  }
  return windows.get(key);
};

try {
for await (const line of lines) {
  const cols = line.split(",");
  if (!header) {
    header = Object.fromEntries(cols.map((name, index) => [name, index]));
    continue;
  }
  const metric = cols[header.metric_name];
  const ts = Number(cols[header.timestamp]);
  const value = Number(cols[header.metric_value]);
  start ??= ts;
  const w = bucket(ts);
  if (metric === "http_req_duration") {
    w.durations.push(value);
    w.requests += 1;
  } else if (metric === "unexpected_failures") {
    w.unexpected[0] += value;
    w.unexpected[1] += 1;
  } else if (metric === "socket_join_success") {
    w.sockets[0] += value;
    w.sockets[1] += 1;
  } else if (metric === "vus") {
    w.vus = Math.max(w.vus, value);
  } else if (metric === "expected_playlist_conflicts") {
    w.conflicts += value;
  }
}
} catch (error) {
  // A run stopped mid-write leaves a truncated gzip stream; keep what was read.
  if (error?.code !== "Z_BUF_ERROR") throw error;
  console.error("Note: metrics file is truncated; reporting the windows read so far.");
}

const resources = [];
if (resourcesFile && existsSync(resourcesFile)) {
  const [head, ...rows] = readFileSync(resourcesFile, "utf8").trim().split("\n");
  const names = head.split(",");
  for (const row of rows) resources.push(Object.fromEntries(row.split(",").map((v, i) => [names[i], v])));
}
const perWindow = Math.max(1, Math.round(windowSeconds / 5));
const percentile = (sorted, p) => sorted[Math.min(sorted.length - 1, Math.floor((p / 100) * sorted.length))] ?? NaN;
const avg = (rows, key) => rows.reduce((s, r) => s + Number(r[key] || 0), 0) / (rows.length || 1);
const max = (rows, key) => rows.reduce((m, r) => Math.max(m, Number(r[key] || 0)), 0);

console.log("| Users | Req/s | p95 ms | p99 ms | Unexpected failures | Realtime joins | Playlist conflicts | API CPU avg/max | API RAM | PostgreSQL CPU avg | SLO |");
console.log("|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|:---:|");
let capacity = 0;
for (const [key, w] of [...windows.entries()].sort((a, b) => a[0] - b[0])) {
  if (!w.requests) continue;
  const sorted = w.durations.sort((a, b) => a - b);
  const p95 = percentile(sorted, 95);
  const p99 = percentile(sorted, 99);
  const failures = w.unexpected[1] ? w.unexpected[0] / w.unexpected[1] : 0;
  const sockets = w.sockets[1] ? w.sockets[0] / w.sockets[1] : 1;
  const ok = p95 < SLO.p95 && p99 < SLO.p99 && failures < SLO.failures && sockets > SLO.sockets;
  if (ok) capacity = Math.max(capacity, w.vus);
  const rows = resources.slice(key * perWindow, (key + 1) * perWindow);
  console.log(
    `| ${w.vus} | ${(w.requests / windowSeconds).toFixed(1)} | ${p95.toFixed(0)} | ${p99.toFixed(0)} | ` +
      `${(failures * 100).toFixed(2)}% | ${(sockets * 100).toFixed(1)}% | ${w.conflicts} | ` +
      `${rows.length ? `${avg(rows, "api_cpu").toFixed(0)}% / ${max(rows, "api_cpu").toFixed(0)}%` : "-"} | ` +
      `${rows.length ? `${max(rows, "api_mib")} MiB` : "-"} | ` +
      `${rows.length ? `${avg(rows, "postgres_cpu").toFixed(0)}%` : "-"} | ${ok ? "PASS" : "FAIL"} |`,
  );
}
console.log(`\nHighest concurrent-user window meeting every SLO: ${capacity}`);
