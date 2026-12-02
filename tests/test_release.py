"""Exercise release decisions with recorded-shape ECS responses; no AWS calls."""
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import release


def steady(revision):
    return {"desiredCount": 2, "taskDefinition": revision, "deployments": [
        {"id": revision, "taskDefinition": revision, "rolloutState": "COMPLETED", "runningCount": 2}],
        "events": [{"message": "deployment id-candidate failed health checks"}]}


def response(command, *args):
    if command == "describe-task-definition":
        return {"taskDefinition": {"family": "demo", "taskRoleArn":"app-role",
                "executionRoleArn":"pull-role", "networkMode":"awsvpc", "requiresCompatibilities":["FARGATE"],
                "cpu":"256", "memory":"512", "containerDefinitions": [{"name": "web", "environment": []}]}}
    if command == "register-task-definition":
        return {"taskDefinition": {"taskDefinitionArn": "new"}}
    if command == "update-service":
        return {"service": {"deployments": [{"taskDefinition": "new", "id": "id-candidate"}]}}
    raise AssertionError(command)


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        old = os.getcwd()
        os.chdir(work.name)
        self.addCleanup(os.chdir, old)
        for context in [
            patch.dict(os.environ, {"APP_URL":"https://sandbox.invalid/", "IMAGE":"test@sha256:sample",
                                    "GITHUB_SHA":"release-b"}),
            patch.object(release, "ecs", side_effect=response),
            patch.object(release, "sample", side_effect=lambda url, stop, rows, start: rows.append(True)),
        ]:
            context.start()
            self.addCleanup(context.stop)

    def exercise(self, fault, final, served):
        with patch.object(release, "service", side_effect=[steady("old"), steady(final)]), \
             patch.object(release, "check", side_effect=[(True,"release-a",1),(True,served,1)]):
            release.run(fault)
        return json.loads(Path("evidence/summary.json").read_text())

    def test_rollback_recovers_original_release(self):
        result = self.exercise(True, "old", "release-a")
        self.assertEqual(result["outcome"], "rolled_back")
        self.assertEqual(result["failed_requests"], 0)

    def test_normal_release_reaches_new_revision(self):
        self.assertEqual(self.exercise(False,"new","release-b")["outcome"], "deployed")

    def test_ordinary_release_rollback_fails(self):
        with self.assertRaisesRegex(RuntimeError, "rolled back"):
            self.exercise(False,"old","release-a")

    def test_accepted_fault_cannot_pass_the_drill(self):
        with self.assertRaisesRegex(RuntimeError, "unexpectedly"):
            self.exercise(True,"new","release-b")

    def test_degraded_baseline_cannot_start_an_update(self):
        with patch.object(release, "service", return_value=steady("old")), \
             patch.object(release, "check", return_value=(False,"error",1)):
            with self.assertRaisesRegex(RuntimeError, "baseline"):
                release.run(True)
        release.ecs.assert_not_called()
