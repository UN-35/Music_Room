import http from 'k6/http';
import { check, sleep } from 'k6';
export const options = { vus: 5, duration: '10s', thresholds: { http_req_failed: ['rate<0.05'] } };
export default function () { const base = __ENV.API_URL || 'http://127.0.0.1:3000'; const token = __ENV.ACCESS_TOKEN || ''; const response = http.get(`${base}/v1/vote-events`, { headers: { Authorization: `Bearer ${token}` } }); check(response, { 'discovery responds': (r) => r.status === 200 || r.status === 401 }); sleep(1); }
