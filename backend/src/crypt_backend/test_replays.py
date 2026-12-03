from datetime import UTC, date, datetime, timedelta
from hashlib import sha256
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import TestCase, override_settings

from .accounts.sessions import encode_access, start_session
from .models import Attempt, Day, Run


@override_settings(AUTH_SIGNING_KEY="replay-test-key-of-at-least-thirty-two-bytes")
class ReplayApiTests(TestCase):
    def test_new_day_uses_current_rules_by_default(self):
        with patch("crypt_backend.views.utc_today", return_value=date(2026, 12, 2)):
            self.assertEqual(self.client.get("/api/day").json()["rules"], 3)

    def test_current_record_is_verified_and_earlier_format_is_rejected(self):
        payload = {"attempt_id": str(self.attempt.pk), "record": "3:00000001:8"}
        self.run.delete()
        verified = {
            "score": 215,
            "depth": 2,
            "kills": 2,
            "status": "escaped",
            "state_hash": "B0E38BEE",
        }
        with patch("crypt_backend.views.verify_run", return_value=verified) as verifier:
            response = self.client.post(
                "/api/runs", payload, content_type="application/json", **self.owner
            )
            self.assertEqual(response.status_code, 201)
            verifier.assert_called_once_with(1, 3, payload["record"])
        replay = self.client.get(
            f"/api/runs/{response.json()['id']}/replay", **self.owner
        )
        self.assertEqual(
            replay.json(),
            {
                "run": response.json(),
                "rules": 3,
                "seed": 1,
                "record": payload["record"],
            },
        )
        payload["record"] = "2:00000001:8"
        mismatch = self.client.post(
            "/api/runs", payload, content_type="application/json", **self.owner
        )
        self.assertEqual(mismatch.status_code, 422)

    def setUp(self):
        self.day = Day.objects.create(date=date(2026, 12, 1), seed=1)
        owner = get_user_model().objects.create_user("replay-owner")
        viewer = get_user_model().objects.create_user("replay-viewer")
        self.owner = self.authorization(owner)
        self.viewer = self.authorization(viewer)
        self.attempt = Attempt.objects.create(
            account=owner, day=self.day, start_key=uuid4()
        )
        self.run = self.create_run(self.attempt)

    @staticmethod
    def authorization(user):
        token = encode_access(start_session(user).session)["access_token"]
        return {"HTTP_AUTHORIZATION": f"Bearer {token}"}

    def create_run(self, attempt=None):
        record = "3:00000001:8"
        return Run.objects.create(
            day=self.day,
            attempt=attempt,
            record=record,
            record_digest=sha256(record.encode()).hexdigest(),
            score=105,
            depth=2,
            kills=1,
            status="dead",
            state_hash="92381467",
        )

    def read(self, run, **auth):
        return self.client.get(f"/api/runs/{run.pk}/replay", **auth)

    def test_owner_can_read_today_and_viewer_can_read_after_utc_rollover(self):
        with patch("crypt_backend.views.utc_today", return_value=self.day.pk):
            owner = self.read(self.run, **self.owner)
            self.assertEqual(owner.status_code, 200)
            self.assertIn("no-store", owner["Cache-Control"])
            self.assertEqual(
                owner.json(),
                {
                    "run": {
                        "id": self.run.pk,
                        "date": "2026-12-01",
                        "score": 105,
                        "depth": 2,
                        "kills": 1,
                        "status": "dead",
                        "state_hash": "92381467",
                    },
                    "seed": 1,
                    "rules": 3,
                    "record": self.run.record,
                },
            )
            blocked = self.read(self.run, **self.viewer)
            self.assertEqual(blocked.status_code, 409)
            self.assertEqual(blocked.json(), {"error": "replay_locked"})
        with patch("crypt_backend.views.utc_today", return_value=date(2026, 12, 2)):
            self.assertEqual(self.read(self.run, **self.viewer).json(), owner.json())
        self.assertEqual(Attempt.objects.count(), 1)

    def test_authentication_history_and_invalid_stored_seed(self):
        historical = self.create_run()
        with patch("crypt_backend.views.utc_today", return_value=self.day.pk):
            self.assertEqual(self.read(historical, **self.owner).status_code, 409)
        with patch("crypt_backend.views.utc_today", return_value=date(2026, 12, 2)):
            unauthorized = self.read(historical)
            self.assertEqual(unauthorized.status_code, 401)
            self.assertEqual(self.read(historical, **self.viewer).status_code, 200)
            historical.record = "3:00000002:8"
            historical.save(update_fields=["record"])
            unavailable = self.read(historical, **self.viewer)
            self.assertEqual(unavailable.status_code, 409)
            self.assertEqual(unavailable.json(), {"error": "replay_unavailable"})

    def test_midnight_utc_unlocks_for_viewers_regardless_of_attempt(self):
        played = get_user_model().objects.create_user("played-viewer")
        played_run = self.create_run(
            Attempt.objects.create(account=played, day=self.day, start_key=uuid4())
        )
        played_auth = self.authorization(played)
        higher = self.create_run()
        higher.score = self.run.score + 1
        higher.save(update_fields=["score"])
        table_url = "/api/leaderboard?date=2026-12-01"
        midnight = datetime(2026, 12, 2, tzinfo=UTC)
        with patch("crypt_backend.views.datetime", wraps=datetime) as clock:
            clock.now.side_effect = lambda zone: (
                midnight - timedelta(seconds=1)
            ).astimezone(zone)
            before = self.client.get(table_url).json()
            for auth in (self.viewer, played_auth):
                reply = self.read(self.run, **auth)
                self.assertEqual(reply.status_code, 409)
                self.assertEqual(reply.json(), {"error": "replay_locked"})

            clock.now.side_effect = midnight.astimezone
            for auth in (self.viewer, played_auth):
                reply = self.read(self.run, **auth)
                self.assertEqual(reply.status_code, 200)
                self.assertEqual(reply.json()["record"], self.run.record)
            self.assertEqual(self.client.get(table_url).json(), before)
            self.assertTrue(
                all(call.args == (UTC,) for call in clock.now.call_args_list)
            )

        self.assertEqual(
            [run["id"] for run in before["runs"]],
            [higher.pk, self.run.pk, played_run.pk],
        )
        for run in before["runs"]:
            self.assertEqual(
                set(run),
                {"id", "date", "score", "depth", "kills", "status", "state_hash"},
            )
        self.assertEqual(Attempt.objects.count(), 2)

    def test_hides_old_attempts_results_and_graves_from_the_current_game(self):
        self.day.rules = 2
        self.day.save(update_fields=["rules"])
        day = self.day.pk.isoformat()
        with patch("crypt_backend.views.utc_today", return_value=self.day.pk):
            daily = self.client.get("/api/day")
            self.assertEqual(daily.status_code, 409)
            self.assertEqual(daily.json(), {"error": "day_unavailable"})
            start = self.client.post(
                "/api/attempts",
                {"date": day, "start_key": str(uuid4())},
                content_type="application/json",
                **self.viewer,
            )
            self.assertEqual(start.status_code, 409)
            self.assertEqual(start.json(), {"error": "day_unavailable"})
        attempt = self.client.get("/api/attempts", {"date": day}, **self.owner)
        self.assertEqual(attempt.json(), {"attempt": None})
        submit = self.client.post(
            "/api/runs",
            {"attempt_id": str(self.attempt.pk), "record": "3:00000001:8"},
            content_type="application/json",
            **self.owner,
        )
        self.assertEqual(submit.status_code, 404)
        self.assertEqual(self.read(self.run, **self.owner).status_code, 404)
        leaderboard = self.client.get("/api/leaderboard", {"date": day})
        self.assertEqual(leaderboard.json(), {"date": day, "runs": []})
        self.assertEqual(
            self.client.get(f"/api/runs/{self.run.pk}/grave", **self.owner).status_code,
            404,
        )
        self.assertEqual(
            self.client.get(
                "/api/graves", {"date": day, "floor": 2}, **self.viewer
            ).status_code,
            404,
        )
        self.day.refresh_from_db()
        self.assertEqual((self.day.seed, self.day.rules), (1, 2))
        self.assertEqual(Attempt.objects.count(), 1)
