"""가용성 측정용 프로브: 일정 간격으로 서비스에 요청해 시각·상태·처리 서버·지연을 CSV로 남긴다.
장애 주입(서버 종료 등) 동안 켜 두고, 끝나면 --report 로 중단 시간과 실패 수를 계산한다.

  python3 scripts/probe.py --url http://<ALB>/users/1/stats --out evidence/raw/probe.csv --hz 5
  python3 scripts/probe.py --report evidence/raw/probe.csv
"""
import argparse
import csv
import time
import urllib.error
import urllib.request
from datetime import datetime


def run(url: str, out: str, hz: float, seconds: float):
    interval = 1.0 / hz
    end = time.time() + seconds if seconds else float("inf")
    with open(out, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["ts", "iso", "status", "instance", "latency_ms"])
        while time.time() < end:
            t0 = time.time()
            status, inst = 0, ""
            try:
                with urllib.request.urlopen(url, timeout=2) as r:
                    status = r.status
                    inst = r.headers.get("X-Instance", "")
            except urllib.error.HTTPError as e:
                status = e.code
            except Exception:
                status = 0  # 연결 실패·타임아웃
            lat = (time.time() - t0) * 1000
            w.writerow([f"{t0:.3f}", datetime.fromtimestamp(t0).strftime("%H:%M:%S.%f")[:-3], status, inst, f"{lat:.1f}"])
            f.flush()
            time.sleep(max(0.0, interval - (time.time() - t0)))


def report(path: str):
    rows = list(csv.DictReader(open(path)))
    total = len(rows)
    fails = [r for r in rows if r["status"] != "200"]
    print(f"총 요청 {total}, 실패 {len(fails)} ({len(fails) / total * 100:.2f}%)")
    if fails:
        first, last = float(fails[0]["ts"]), float(fails[-1]["ts"])
        print(f"첫 실패 {fails[0]['iso']} ~ 마지막 실패 {fails[-1]['iso']} → 영향 구간 {last - first:.1f}초")
        # 연속 실패 구간(완전 중단) 중 가장 긴 것
        longest, cur, start = 0.0, None, None
        for r in rows:
            if r["status"] != "200":
                start = start or float(r["ts"])
                cur = float(r["ts"])
                longest = max(longest, cur - start)
            else:
                start = None
        print(f"가장 긴 연속 실패(완전 중단) {longest:.1f}초")
    insts = {}
    for r in rows:
        if r["status"] == "200":
            insts[r["instance"]] = insts.get(r["instance"], 0) + 1
    print("처리한 서버별 요청 수:", insts)
    lats = sorted(float(r["latency_ms"]) for r in rows if r["status"] == "200")
    if lats:
        print(f"성공 요청 지연 p50 {lats[len(lats) // 2]:.0f}ms, p95 {lats[int(len(lats) * 0.95) - 1]:.0f}ms")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--url")
    ap.add_argument("--out", default="probe.csv")
    ap.add_argument("--hz", type=float, default=5)
    ap.add_argument("--seconds", type=float, default=0)
    ap.add_argument("--report")
    a = ap.parse_args()
    report(a.report) if a.report else run(a.url, a.out, a.hz, a.seconds)
