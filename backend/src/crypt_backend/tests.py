import json
import subprocess
from datetime import date, timedelta
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import SimpleTestCase, TestCase

from .models import Attempt, Day, Run
from .verifier import InvalidRecord, VerificationUnavailable, verify_run

DAY = date(2026, 11, 24)
START_KEY = "950b4498-33d2-4f2c-8f5b-8ae1bed5a85f"
RECORD = "3:000000ab:8a"
RESULT = {
    "score": 130,
    "depth": 1,
    "kills": 3,
    "status": "dead",
    "state_hash": "FE272080",
}


class ApiTests(TestCase):
    def setUp(self):
        self.today = patch("crypt_backend.views.utc_today", return_value=DAY)
        self.today.start()
        self.addCleanup(self.today.stop)
        users = get_user_model()
        self.account = users.objects.create_user("player")
        self.other_account = users.objects.create_user("another-player")
        auth = patch(
            "crypt_backend.views.authenticate_request",
            side_effect=lambda req: {
                "Bearer player": self.account,
                "Bearer another-player": self.other_account,
            }.get(req.headers.get("Authorization")),
        )
        auth.start()
        self.addCleanup(auth.stop)
        self.authorization = {"HTTP_AUTHORIZATION": "Bearer player"}

    def submit(self, attempt, record=RECORD, **authorization):
        return self.client.post(
            "/api/runs",
            {"attempt_id": str(attempt.pk), "record": record},
            content_type="application/json",
            **(authorization or self.authorization),
        )

    def start(self, day=DAY, key=START_KEY, **authorization):
        return self.client.post(
            "/api/attempts",
            {"date": day.isoformat(), "start_key": key},
            content_type="application/json",
            **(authorization or self.authorization),
        )

    def status(self, day=DAY, **authorization):
        return self.client.get(
            "/api/attempts",
            {"date": day.isoformat()},
            **(authorization or self.authorization),
        )

    def issue(self, day=DAY, seed=171):
        return Day.objects.create(date=day, seed=seed, rules=3)

    def create_attempt(self, day=None, account=None):
        return Attempt.objects.create(
            account=account or self.account,
            day=day or self.issue(),
            start_key=uuid4(),
        )

    def test_legacy_anonymous_submit_is_rejected(self):
        body = {"date": DAY.isoformat(), "record": RECORD}
        response = self.client.post("/api/runs", body, content_type="application/json")
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json(), {"error": "authentication_required"})
        self.assertIn("no-store", response["Cache-Control"])
        response = self.client.post(
            "/api/runs", body, content_type="application/json", **self.authorization
        )
        self.assertEqual(response.status_code, 400)

    def test_daily_attempt_is_scoped_to_the_owner_and_preserves_start_key(self):
        self.issue()
        self.assertEqual(self.status().json(), {"attempt": None})
        first = self.start()
        retry = self.start()
        another_client = self.start(key=str(uuid4()))
        another_player = self.start(HTTP_AUTHORIZATION="Bearer another-player")
        self.assertEqual(first.status_code, 201)
        self.assertEqual(retry.status_code, 200)
        self.assertEqual(retry.json(), first.json())
        self.assertTrue(first.json()["can_initialize"])
        self.assertEqual(another_client.status_code, 200)
        self.assertFalse(another_client.json()["can_initialize"])
        self.assertEqual(another_client.json()["attempt"], first.json()["attempt"])
        self.assertEqual(another_player.status_code, 201)
        self.assertNotEqual(
            another_player.json()["attempt"]["id"], first.json()["attempt"]["id"]
        )
        self.assertEqual(Attempt.objects.count(), 2)
        self.assertEqual(self.status().json(), {"attempt": first.json()["attempt"]})
        self.assertIn("no-store", self.status()["Cache-Control"])

    def test_anonymous_attempts_are_rejected(self):
        response = self.client.get("/api/attempts", {"date": DAY.isoformat()})
        self.assertEqual(response.status_code, 401)
        response = self.start(HTTP_AUTHORIZATION="Bearer invalid")
        self.assertEqual(response.status_code, 401)
        self.assertFalse(Attempt.objects.exists())

    def test_attempt_start_retries_existing_intent_across_midnight(self):
        first = self.start()
        tomorrow = DAY + timedelta(days=1)
        with patch("crypt_backend.views.utc_today", return_value=tomorrow):
            retry = self.start()
            self.assertEqual(retry.status_code, 200)
            self.assertEqual(retry.json(), first.json())
            different_start = self.start(key=str(uuid4()))
            self.assertEqual(different_start.status_code, 409)
            self.assertEqual(different_start.json(), {"error": "day_changed"})
            self.assertEqual(self.start(day=tomorrow).status_code, 201)
        self.assertEqual(Attempt.objects.count(), 2)

    def test_attempt_lookup_does_not_issue_day_and_start_validates_input(self):
        self.assertEqual(self.status().json(), {"attempt": None})
        self.assertFalse(Day.objects.exists())
        self.assertEqual(self.start(key="not-a-uuid").status_code, 400)
        self.assertEqual(
            self.start(day=DAY + timedelta(days=1)).json(), {"error": "day_changed"}
        )
        self.assertFalse(Day.objects.exists())

    @patch("crypt_backend.views.randbits", side_effect=[4294967295, 15])
    def test_day_is_stable_for_each_utc_date(self, randbits):
        expected = {"date": DAY.isoformat(), "seed": 4294967295, "rules": 3}
        first = self.client.get("/api/day")
        self.assertEqual(first.status_code, 200)
        self.assertEqual(first.json(), expected)
        self.assertEqual(self.client.get("/api/day").json(), expected)
        tomorrow = DAY + timedelta(days=1)
        with patch("crypt_backend.views.utc_today", return_value=tomorrow):
            second = self.client.get("/api/day").json()
        self.assertEqual(second, {"date": tomorrow.isoformat(), "seed": 15, "rules": 3})
        self.assertEqual(randbits.call_count, 2)

    @patch("crypt_backend.views.verify_run", return_value=RESULT)
    def test_runs_use_verified_scores_and_deduplicate_canonical_records(self, verify):
        attempt = self.create_attempt()
        first = self.submit(attempt, "3:000000AB:8a")
        repeat = self.submit(attempt)
        self.assertEqual(first.status_code, 201)
        self.assertEqual(repeat.status_code, 200)
        self.assertEqual(first.json(), repeat.json())
        self.assertEqual(first.json(), {"id": 1, "date": DAY.isoformat(), **RESULT})
        self.assertEqual(Run.objects.get().record, RECORD)
        self.assertEqual(self.status().json()["attempt"]["result"], first.json())
        self.assertEqual(self.status().json()["attempt"]["status"], "verified")
        conflicting = self.submit(attempt, "3:000000ab:7a")
        self.assertEqual(conflicting.status_code, 409)
        self.assertEqual(conflicting.json(), {"error": "attempt_already_verified"})
        verify.assert_called_once_with(171, 3, RECORD)

    @patch("crypt_backend.views.verify_run", return_value=RESULT)
    def test_same_record_for_two_owners_creates_two_results(self, verify):
        first_attempt = self.create_attempt()
        second_attempt = self.create_attempt(
            day=first_attempt.day, account=self.other_account
        )
        first = self.submit(first_attempt)
        second = self.submit(second_attempt, HTTP_AUTHORIZATION="Bearer another-player")
        self.assertEqual(first.status_code, 201)
        self.assertEqual(second.status_code, 201)
        self.assertNotEqual(first.json()["id"], second.json()["id"])
        self.assertEqual(Run.objects.filter(record=RECORD).count(), 2)
        self.assertEqual(verify.call_count, 2)

    @patch("crypt_backend.views.verify_run", return_value=RESULT)
    def test_submission_after_midnight_uses_original_day(self, verify):
        attempt = self.create_attempt()
        tomorrow = DAY + timedelta(days=1)
        with patch("crypt_backend.views.utc_today", return_value=tomorrow):
            first = self.submit(attempt)
            retry = self.submit(attempt)
            self.assertEqual(first.status_code, 201)
            self.assertEqual(retry.status_code, 200)
            self.assertEqual(retry.json(), first.json())
            self.assertEqual(first.json()["date"], DAY.isoformat())
            self.assertEqual(
                self.client.get("/api/leaderboard").json(),
                {"date": tomorrow.isoformat(), "runs": []},
            )
        verify.assert_called_once_with(171, 3, RECORD)

    @patch("crypt_backend.views.verify_run")
    def test_bad_payloads_cannot_reach_verification(self, verify):
        attempt = str(self.create_attempt().pk)
        cases = [
            (b'{"date":', "application/json"),
            (
                b'{"attempt_id":"id","attempt_id":"id","record":"x"}',
                "application/json",
            ),
            (b"[" * 17_000, "application/json"),
            (b"[" * 2_000 + b"]" * 2_000, "application/json"),
            ({"attempt_id": 57, "record": RECORD}, "application/json"),
            ({"attempt_id": "not-a-uuid", "record": RECORD}, "application/json"),
            ({"attempt_id": attempt, "record": 57}, "application/json"),
            (
                {"attempt_id": attempt, "record": RECORD, "score": 999},
                "application/json",
            ),
            (
                {"attempt_id": attempt, "record": "3:000000ab:" + "8" * 10_001},
                "application/json",
            ),
            (b"record", "text/plain"),
        ]
        for body, content_type in cases:
            with self.subTest(body=str(body)[:80], content_type=content_type):
                response = self.client.post(
                    "/api/runs", body, content_type=content_type, **self.authorization
                )
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.json(), {"error": "bad_payload"})
        verify.assert_not_called()

    @patch("crypt_backend.views.verify_run")
    def test_replays_require_the_owners_attempt_and_correct_rules_and_seed(
        self, verify
    ):
        unknown = self.submit(SimpleNamespace(pk=uuid4()))
        self.assertEqual(unknown.status_code, 404)
        self.assertEqual(unknown.json(), {"error": "unknown_attempt"})
        attempt = self.create_attempt()
        foreign = self.submit(attempt, HTTP_AUTHORIZATION="Bearer another-player")
        self.assertEqual(foreign.status_code, 404)
        self.assertEqual(foreign.json(), unknown.json())
        for record in [
            "3:000000ab:8A",
            "3:000000ab:8a\n",
            "000000ab:8a",
            "3:00000000:8a",
        ]:
            with self.subTest(record=record):
                response = self.submit(attempt, record)
                self.assertEqual(response.status_code, 422)
                self.assertEqual(response.json(), {"error": "invalid_record"})
        verify.assert_not_called()

    @patch("crypt_backend.views.verify_run")
    def test_only_verified_results_are_saved(self, verify):
        attempt = self.create_attempt()
        verify.side_effect = [InvalidRecord, VerificationUnavailable]
        first = self.submit(attempt)
        self.assertEqual(first.status_code, 422)
        self.assertEqual(first.json(), {"error": "invalid_record"})
        second = self.submit(attempt)
        self.assertEqual(second.status_code, 503)
        self.assertEqual(second.json(), {"error": "verification_unavailable"})
        self.assertEqual(Run.objects.count(), 0)

    def test_leaderboard_is_scoped_ranked_and_limited(self):
        old_day = DAY - timedelta(days=1)
        self.issue(day=old_day)
        self.issue()
        for index, score in enumerate([10, 40, 40, 15, 25, 20, 20, 15, 30, 5, 15]):
            Run.objects.create(
                day_id=DAY,
                record=RECORD,
                record_digest=str(index),
                **{**RESULT, "score": score},
            )
        Run.objects.create(day_id=old_day, record=RECORD, record_digest="old", **RESULT)
        board = self.client.get("/api/leaderboard").json()
        self.assertEqual(board["date"], DAY.isoformat())
        self.assertEqual(
            [run["id"] for run in board["runs"]], [2, 3, 9, 5, 6, 7, 4, 8, 11, 1]
        )
        old_board = self.client.get(
            "/api/leaderboard", {"date": old_day.isoformat()}
        ).json()
        self.assertEqual(old_board["date"], old_day.isoformat())
        self.assertEqual(len(old_board["runs"]), 1)
        self.assertEqual(
            self.client.get("/api/leaderboard", {"date": "yesterday"}).status_code, 400
        )

    def test_reading_an_empty_leaderboard_does_not_issue_the_day(self):
        response = self.client.get("/api/leaderboard")
        self.assertEqual(response.json(), {"date": DAY.isoformat(), "runs": []})
        self.assertEqual(Day.objects.count(), 0)

    def test_cors_is_limited_to_local_client_and_necessary_methods(self):
        origin = "http://localhost:8080"
        preflight = {
            "HTTP_ORIGIN": origin,
            "HTTP_ACCESS_CONTROL_REQUEST_METHOD": "POST",
            "HTTP_ACCESS_CONTROL_REQUEST_HEADERS": "Content-Type, Authorization",
        }
        response = self.client.options("/api/runs", **preflight)
        self.assertEqual(response.status_code, 204)
        self.assertEqual(response["Access-Control-Allow-Origin"], origin)
        self.assertEqual(response["Access-Control-Allow-Methods"], "POST")
        self.assertEqual(
            set(
                response["Access-Control-Allow-Headers"]
                .lower()
                .replace(" ", "")
                .split(",")
            ),
            {"authorization", "content-type"},
        )
        attempts_get = self.client.options(
            "/api/attempts",
            **{
                **preflight,
                "HTTP_ACCESS_CONTROL_REQUEST_METHOD": "GET",
                "HTTP_ACCESS_CONTROL_REQUEST_HEADERS": "Authorization",
            },
        )
        self.assertEqual(attempts_get.status_code, 204)
        self.assertEqual(attempts_get["Access-Control-Allow-Methods"], "GET")
        invalid_headers = {
            **preflight,
            "HTTP_ACCESS_CONTROL_REQUEST_HEADERS": "X-Other",
        }
        self.assertEqual(
            self.client.options("/api/runs", **invalid_headers).status_code, 403
        )
        self.assertEqual(self.client.options("/api/day", **preflight).status_code, 403)
        self.assertEqual(
            self.client.get("/api/day", HTTP_ORIGIN=origin)[
                "Access-Control-Allow-Origin"
            ],
            origin,
        )
        unapproved = self.client.get(
            "/api/day", HTTP_ORIGIN="http://localhost:8080.example.com"
        )
        self.assertNotIn("Access-Control-Allow-Origin", unapproved)
        self.assertNotIn("Access-Control-Allow-Credentials", response)
        self.assertEqual(self.client.get("/api/day/").status_code, 404)
        self.assertEqual(
            self.client.get("/api/day", HTTP_HOST="example.com").status_code, 400
        )


class VerifierTests(SimpleTestCase):
    @patch.dict("os.environ", {"CRYPT_VERIFIER_EXECUTABLE": "/tmp/verify-run"})
    @patch("crypt_backend.verifier.subprocess.run")
    def test_sends_replay_to_executable_and_validates_result(self, run):
        run.return_value = subprocess.CompletedProcess([], 0, json.dumps(RESULT), "")
        self.assertEqual(verify_run(171, 3, RECORD), RESULT)
        args, options = run.call_args
        self.assertEqual(args[0], ["/tmp/verify-run", "--death-position"])
        self.assertEqual(
            json.loads(options["input"]), {"seed": 171, "rules": 3, "record": RECORD}
        )
        self.assertEqual(options["timeout"], 8)
        self.assertTrue((options["cwd"] / "engine").is_dir())

    @patch("crypt_backend.verifier.subprocess.run")
    def test_accepts_only_well_formed_verified_death_coordinates(self, run):
        extended = {**RESULT, "death_position": {"x": 79, "y": 39}}
        run.return_value = subprocess.CompletedProcess([], 0, json.dumps(extended), "")
        self.assertEqual(verify_run(171, 3, RECORD), extended)
        invalid = [
            {**extended, "status": "escaped"},
            {**RESULT, "death_position": None},
            {**RESULT, "death_position": {"x": 1}},
            {**RESULT, "death_position": {"x": 1, "y": 2, "floor": 2}},
            {**RESULT, "death_position": {"x": True, "y": 2}},
            {**RESULT, "death_position": {"x": -1, "y": 2}},
            {**RESULT, "death_position": {"x": 80, "y": 2}},
            {**RESULT, "death_position": {"x": 0, "y": 40}},
        ]
        for value in invalid:
            with self.subTest(result=value):
                run.return_value = subprocess.CompletedProcess(
                    [], 0, json.dumps(value), ""
                )
                with self.assertRaises(VerificationUnavailable):
                    verify_run(171, 3, RECORD)

    @patch("crypt_backend.verifier.subprocess.run")
    def test_distinguishes_invalid_replay_from_an_unavailable_verifier(self, run):
        run.return_value = subprocess.CompletedProcess([], 2, "", "")
        with self.assertRaises(InvalidRecord):
            verify_run(171, 3, RECORD)
        bad_outputs = [
            (1, ""),
            (0, "not JSON"),
            (0, json.dumps({**RESULT, "score": True})),
            (0, json.dumps({**RESULT, "score": -1})),
            (0, json.dumps({**RESULT, "depth": 3})),
            (0, json.dumps({**RESULT, "status": "playing"})),
            (0, json.dumps({**RESULT, "state_hash": "fe272080"})),
        ]
        for exit_code, output in bad_outputs:
            with self.subTest(exit_code=exit_code, output=output):
                run.return_value = subprocess.CompletedProcess(
                    [], exit_code, output, ""
                )
                with self.assertRaises(VerificationUnavailable):
                    verify_run(171, 3, RECORD)
        run.side_effect = subprocess.TimeoutExpired(["dart"], 8)
        with self.assertRaises(VerificationUnavailable):
            verify_run(171, 3, RECORD)
