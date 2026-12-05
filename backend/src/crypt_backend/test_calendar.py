from datetime import UTC, date, datetime
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import TestCase, override_settings

from .accounts.sessions import encode_access, start_session
from .models import Attempt, Day, Run


@override_settings(AUTH_SIGNING_KEY="calendar-test-key-of-at-least-thirty-two-bytes")
class CalendarApiTests(TestCase):
    def setUp(self):
        self.owner = self.player("calendar-player")
        self.other = self.player("another-player")
        self.headers = self.bearer(self.owner)

    @staticmethod
    def player(username):
        return get_user_model().objects.create_user(
            username, date_joined=datetime(2023, 12, 31, 23, 45, tzinfo=UTC)
        )

    @staticmethod
    def bearer(user):
        token = encode_access(start_session(user).session)["access_token"]
        return {"HTTP_AUTHORIZATION": f"Bearer {token}"}

    def attempt(self, player, day, *, rules=Day.CURRENT_RULES, outcome=None):
        dungeon, _ = Day.objects.get_or_create(
            date=day, defaults={"seed": 1, "rules": rules}
        )
        attempt = Attempt.objects.create(day=dungeon, account=player, start_key=uuid4())
        if outcome is None:
            return None
        return Run.objects.create(
            day=dungeon,
            attempt=attempt,
            score=25,
            depth=1,
            kills=2,
            status=outcome,
            state_hash="ABCD1234",
            record="3:00000001:8",
        )

    def history(self, month, *, today=date(2024, 3, 1), **query):
        with patch("crypt_backend.views.utc_today", return_value=today):
            return self.client.get(
                "/api/history", {"month": month, **query}, **self.headers
            )

    def test_lists_only_own_current_attempts_in_leap_month(self):
        result = self.attempt(self.owner, date(2024, 2, 29), outcome="dead")
        self.attempt(self.owner, date(2024, 2, 2))
        self.attempt(self.other, date(2024, 2, 3), outcome="escaped")
        self.attempt(self.owner, date(2024, 2, 4), rules=Day.CURRENT_RULES - 1)
        self.attempt(self.owner, date(2024, 3, 1))
        with self.assertNumQueries(2):
            response = self.history("2024-02")
        self.assertIn("no-store", response["Cache-Control"])
        self.assertEqual(
            response.json(),
            {
                "month": "2024-02",
                "today": "2024-03-01",
                "account_since": "2023-12-31",
                "days": [
                    {"date": "2024-02-02", "status": "open", "result": None},
                    {
                        "date": "2024-02-29",
                        "status": "verified",
                        "result": {
                            "id": result.pk,
                            "date": "2024-02-29",
                            "score": 25,
                            "depth": 1,
                            "kills": 2,
                            "status": "dead",
                            "state_hash": "ABCD1234",
                        },
                    },
                ],
            },
        )
        self.assertEqual(Attempt.objects.count(), 5)
        self.assertEqual(Day.objects.count(), 5)

    def test_month_bounds_follow_utc_and_exclude_future_or_pre_registration_days(self):
        self.attempt(self.owner, date(2023, 12, 30))
        self.attempt(self.owner, date(2023, 12, 31))
        self.attempt(self.owner, date(2024, 1, 2))
        december = date(2023, 12, 31)
        january = date(2024, 1, 1)
        self.assertEqual(self.history("2024-01", today=december).status_code, 400)
        self.assertEqual(self.history("2024-01", today=january).json()["days"], [])
        self.assertEqual(
            self.history("2023-12", today=january).json()["days"],
            [
                {"date": "2023-12-31", "status": "open", "result": None},
            ],
        )

    def test_rejects_malformed_month_extra_parameters_and_missing_authentication(self):
        self.assertEqual(self.client.get("/api/history?month=2024-02").status_code, 401)
        for month in (
            "",
            "2024-2",
            "2024-00",
            "2024-13",
            "0000-01",
            "2023-11",
            "2024-04",
        ):
            with self.subTest(month=month):
                self.assertEqual(self.history(month).json(), {"error": "bad_month"})
        self.assertEqual(
            self.history("2024-02", account=self.other.pk).status_code, 400
        )
        self.assertEqual(
            self.client.get(
                "/api/history?month=2024-01&month=2024-02", **self.headers
            ).status_code,
            400,
        )
