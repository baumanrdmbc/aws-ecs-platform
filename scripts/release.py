"""Measure one explicit ECS release against the sandbox's public database-backed endpoint."""
import argparse
import csv
import json
import os
import subprocess
import threading
import time
import urllib.request
from pathlib import Path


def ecs(command, *args):
    data = subprocess.check_output(["aws", "ecs", command, *args, "--output", "json", "--no-cli-pager"])
    return json.loads(data)


def service():
    return ecs("describe-services", "--cluster", "ecs-release-lab", "--services", "ecs-release-lab")["services"][0]


def check(url):
    start = time.monotonic()
    try:
        with urllib.request.urlopen(url, timeout=5) as response:
            body = json.load(response)
            success = response.status == 200 and body.get("database") == "platform"
            return success, body.get("release", ""), round((time.monotonic()-start)*1000)
    except Exception as exc:
        return False, type(exc).__name__, round((time.monotonic()-start)*1000)


def sample(url, stop, rows, start):
    with open("evidence/requests.csv", "w", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["elapsed_s", "ok", "release_or_error", "latency_ms"])
        while not stop.is_set():
            elapsed = round(time.monotonic()-start, 3)
            ok, value, ms = check(url)
            writer.writerow([elapsed, ok, value, ms])
            out.flush()
            rows.append(ok)
            stop.wait(1)


def stable(deployments, desired):
    return (len(deployments) == 1 and deployments[0]["rolloutState"] == "COMPLETED"
            and deployments[0]["runningCount"] == desired and desired >= 2)


def run(fault):
    url, image = os.environ["APP_URL"], os.environ["IMAGE"]
    baseline = service()
    if not stable(baseline["deployments"], baseline["desiredCount"]):
        raise RuntimeError("A healthy, completed deployment is required before starting.")
    ok, original_release, _ = check(url)
    if not ok:
        raise RuntimeError("Database-backed HTTPS baseline failed.")
    old = baseline["taskDefinition"]
    task = ecs("describe-task-definition", "--task-definition", old)["taskDefinition"]
    spec = {key: task[key] for key in ("family", "taskRoleArn", "executionRoleArn", "networkMode",
            "containerDefinitions", "requiresCompatibilities", "cpu", "memory")}
    web = next(c for c in spec["containerDefinitions"] if c["name"] == "web")
    web["image"] = image
    values = {x["name"]: x["value"] for x in web["environment"]}
    values.update(RELEASE=os.environ["GITHUB_SHA"], FAIL_HEALTH="1" if fault else "0")
    web["environment"] = [{"name": key, "value": value} for key, value in sorted(values.items())]
    new = ecs("register-task-definition", "--cli-input-json", json.dumps(spec))["taskDefinition"]["taskDefinitionArn"]
    Path("evidence").mkdir(exist_ok=True)
    stop, rows = threading.Event(), []
    start = time.monotonic()
    worker = threading.Thread(target=sample, args=(url, stop, rows, start))
    worker.start()
    summary = {"previous_revision": old, "candidate_revision": new, "mode": "rollback-drill" if fault else "release",
               "outcome": "incomplete"}
    try:
        response = ecs("update-service", "--cluster", "ecs-release-lab", "--service", "ecs-release-lab",
                       "--task-definition", new)["service"]
        candidate = next(d["id"] for d in response["deployments"] if d["taskDefinition"] == new)
        summary["candidate_deployment"] = candidate
        rollback_seen = False
        while time.monotonic()-start < 1800:
            current = service()
            ds = current["deployments"]
            events = [e["message"] for e in current["events"] if candidate in e["message"]]
            rollback_seen |= any(d["id"] == candidate and d.get("rolloutState") == "FAILED" for d in ds)
            rollback_seen |= any("fail" in e.lower() or "rolling back" in e.lower() for e in events)
            if stable(ds, current["desiredCount"]):
                actual = ds[0]["taskDefinition"]
                if actual == old and rollback_seen and not fault:
                    raise RuntimeError("Release rolled back")
                if fault and actual == new:
                    raise RuntimeError("Fault unexpectedly became the stable release")
                if actual == (old if fault else new) and (rollback_seen or not fault):
                    ok, served, _ = check(url)
                    if ok and served == (original_release if fault else os.environ["GITHUB_SHA"]):
                        summary.update(outcome="rolled_back" if fault else "deployed",
                                       verified_steady_seconds=round(time.monotonic()-start, 2), events=events)
                        break
            time.sleep(5)
        else:
            raise RuntimeError("Timed out waiting for verified steady state. Inspect ECS service events.")
    finally:
        stop.set()
        worker.join()
        summary.update(sampled_requests=len(rows), failed_requests=rows.count(False))
        Path("evidence/summary.json").write_text(json.dumps(summary, indent=2)+"\n")
        print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--fault", action="store_true")
    run(parser.parse_args().fault)
