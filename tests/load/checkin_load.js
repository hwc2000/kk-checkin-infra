// KK 체크인 부하 테스트 (k6). 통계 조회 70% + 체크인 쓰기 30%, 초당 요청 수를 단계적으로 올린다.
// 실행: k6 run -e BASE_URL=http://<ALB> -e PEAK=100 tests/load/checkin_load.js
import http from 'k6/http';
import { check } from 'k6';
import { Rate, Counter } from 'k6/metrics';
import { uuidv4 } from 'https://jslib.k6.io/k6-utils/1.4.0/index.js';

const BASE = __ENV.BASE_URL;
const PEAK = Number(__ENV.PEAK || 100);
const USERS = Number(__ENV.USERS || 3000); // 가정 규모: 가입 3,000명 (가짜 사용자 ID 1..3000)
const HOT = Number(__ENV.HOT || 300); // 시험기간 밤에 실제로 활동하는 사용자 비율 10% 가정
const SUBJECTS = ['robotics', 'infra', 'os', 'network', 'algorithms', 'english'];

export const cacheHit = new Rate('cache_hit');
export const byInstance = new Counter('by_instance');

export const options = {
  scenarios: {
    ramp: {
      executor: 'ramping-arrival-rate',
      startRate: 5,
      timeUnit: '1s',
      preAllocatedVUs: 100,
      maxVUs: Number(__ENV.MAXVUS || 400),
      stages: [
        { target: Math.round(PEAK * 0.2), duration: '30s' },
        { target: Math.round(PEAK * 0.5), duration: '1m' },
        { target: PEAK, duration: '1m' },
        { target: PEAK, duration: __ENV.HOLD || '2m' }, // 피크 유지 (HOLD로 조절)
        { target: 0, duration: '20s' },
      ],
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.01'], // 에러율 SLO 1%
    'http_req_duration{kind:stats}': ['p(95)<300'],
  },
  summaryTrendStats: ['avg', 'p(50)', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

function pickUser() {
  // 80%는 활발한 사용자(HOT) 안에서, 20%는 전체에서 — 캐시가 효과를 보는 현실적인 쏠림
  return Math.random() < 0.8 ? 1 + Math.floor(Math.random() * HOT) : 1 + Math.floor(Math.random() * USERS);
}

export default function () {
  const user = pickUser();
  if (Math.random() < 0.7) {
    const res = http.get(`${BASE}/users/${user}/stats`, { tags: { kind: 'stats' } });
    check(res, { 'stats 200': (r) => r.status === 200 });
    const xc = res.headers['X-Cache'];
    if (xc === 'HIT' || xc === 'MISS') cacheHit.add(xc === 'HIT');
    if (res.headers['X-Instance']) byInstance.add(1, { instance: res.headers['X-Instance'] });
  } else {
    const body = JSON.stringify({
      request_id: uuidv4(),
      user_id: user,
      subject: SUBJECTS[Math.floor(Math.random() * SUBJECTS.length)],
      minutes: 10 + Math.floor(Math.random() * 110),
      done_ratio: Math.floor(Math.random() * 101),
    });
    const res = http.post(`${BASE}/checkins`, body, { headers: { 'Content-Type': 'application/json' }, tags: { kind: 'checkin' } });
    check(res, { 'checkin 201': (r) => r.status === 201 });
  }
}
