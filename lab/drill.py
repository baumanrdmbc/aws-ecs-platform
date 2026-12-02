"""Send actual HTTP traffic through HAProxy while a disposable candidate fails readiness."""
import csv
import io
import json
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from release import check, sample


def until(predicate, description):
    for _ in range(90):
        try:
            if predicate():
                return
        except OSError:
            pass
        time.sleep(1)
    raise RuntimeError(description)


def candidate_rejected():
    try:
        urllib.request.urlopen("http://127.0.0.1:18081/health", timeout=2)
    except urllib.error.HTTPError as exc:
        if exc.code != 503:
            return False
    else:
        return False
    with urllib.request.urlopen("http://127.0.0.1:18404/stats;csv", timeout=3) as res:
        stats = res.read().decode().removeprefix("# ")
    return any(row["svname"] == "candidate" and row["status"].startswith("DOWN")
               and row["check_code"] == "503" for row in csv.DictReader(io.StringIO(stats)))


def main():
    compose = ["docker", "compose", "-f", "lab/compose.yml"]
    url = "http://127.0.0.1:18080/"
    subprocess.run(compose+["up", "-d", "proxy"], check=True)
    until(lambda: check(url)[:2] == (True, "stable"), "Baseline failed")
    Path("evidence").mkdir(exist_ok=True)
    start = time.monotonic()
    stop, rows = threading.Event(), []
    worker = threading.Thread(target=sample, args=(url, stop, rows, start))
    worker.start()
    try:
        subprocess.run(compose+["up", "-d", "candidate"], check=True)
        until(candidate_rejected, "Proxy never confirmed a failed HTTP 503 health check")
        time.sleep(3)
        subprocess.run(compose+["rm", "-s", "-f", "candidate"], check=True)
        until(lambda: check(url)[:2] == (True, "stable"), "Stable release did not serve the database route")
    finally:
        stop.set()
        worker.join()
    result = {"environment":"Docker Compose / HAProxy / PostgreSQL", "health_check_status":503,
              "candidate_removed_by":"test driver","sampled_requests":len(rows),"failed_requests":rows.count(False),
              "verified_steady_seconds":round(time.monotonic()-start,2)}
    print(json.dumps(result,indent=2))
    Path("evidence/summary.json").write_text(json.dumps(result,indent=2)+"\n")
    if not rows or not all(rows):
        raise RuntimeError("Traffic check failed; see evidence/requests.csv")


if __name__ == "__main__":
    main()
