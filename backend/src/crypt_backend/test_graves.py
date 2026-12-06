import json
from datetime import date, timedelta
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import TestCase, override_settings

from .accounts.sessions import encode_access, start_session
from .models import Attempt, Day, Grave, Run

DAY = date(2026, 12, 1)
RECORD = "3:00000001:8"
RESULT = {
    "score": 105,
    "depth": 2,
    "kills": 1,
    "status": "dead",
    "state_hash": "92381467",
}


@override_settings(AUTH_SIGNING_KEY="grave-publication-test-key-at-least-32-bytes")
class GraveApiTests(TestCase):
    def setUp(self):
        day = Day.objects.create(date=DAY, seed=1)
        owner = get_user_model().objects.create_user("grave-owner")
        reader = get_user_model().objects.create_user("grave-reader")
        self.owner = self.authorization(owner)
        self.reader = self.authorization(reader)
        self.attempt = Attempt.objects.create(account=owner, day=day, start_key=uuid4())

    @staticmethod
    def authorization(account):
        token = encode_access(start_session(account).session)["access_token"]
        return {"HTTP_AUTHORIZATION": f"Bearer {token}"}

    def submit(self, result):
        with patch("crypt_backend.views.verify_run", return_value=result) as verify:
            response = self.client.post(
                "/api/runs",
                {"attempt_id": str(self.attempt.pk), "record": RECORD},
                content_type="application/json",
                **self.owner,
            )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(
            response.json(),
            {
                "id": Run.objects.get().pk,
                "date": DAY.isoformat(),
                **RESULT,
                "status": result["status"],
            },
        )
        verify.assert_called_once_with(1, 3, RECORD)
        return response.json()["id"]

    def publish(self, run_id, message, auth=None):
        return self.client.post(
            f"/api/runs/{run_id}/grave",
            {"message": message},
            content_type="application/json",
            **(self.owner if auth is None else auth),
        )

    def test_owner_publishes_verified_death_and_reader_finds_the_original_floor(self):
        run_id = self.submit({**RESULT, "death_position": {"x": 44, "y": 32}})
        url = f"/api/runs/{run_id}/grave"
        self.assertEqual(
            self.client.get(url, **self.owner).json(),
            {"can_publish": True, "grave": None},
        )
        first = self.publish(run_id, "🕯️")
        self.assertEqual(first.status_code, 201)
        self.assertIn("no-store", first["Cache-Control"])
        grave = first.json()
        self.assertEqual(
            grave,
            {
                "id": grave["id"],
                "date": DAY.isoformat(),
                "floor": 2,
                "x": 44,
                "y": 32,
                "message": "🕯️",
            },
        )
        repeat = self.publish(run_id, "🕯️")
        self.assertEqual(repeat.status_code, 200)
        self.assertEqual(repeat.json(), grave)
        self.assertEqual(
            self.publish(run_id, "🔥").json(),
            {"error": "grave_already_published"},
        )
        self.assertEqual(
            self.client.get(url, **self.owner).json(),
            {"can_publish": False, "grave": grave},
        )
        response = self.client.get(
            "/api/graves",
            {"date": DAY.isoformat(), "floor": 2},
            **self.reader,
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn("no-store", response["Cache-Control"])
        self.assertEqual(
            response.json(),
            {
                "date": DAY.isoformat(),
                "floor": 2,
                "graves": [grave],
            },
        )
        self.assertEqual(
            self.client.get(
                "/api/graves",
                {"date": DAY.isoformat(), "floor": 1},
                **self.reader,
            ).json()["graves"],
            [],
        )

    def test_requires_an_authenticated_owner_to_publish_or_query_a_run(self):
        run_id = self.submit({**RESULT, "death_position": {"x": 44, "y": 32}})
        for auth, expected in (({}, 401), (self.reader, 404)):
            self.assertEqual(
                self.client.get(f"/api/runs/{run_id}/grave", **auth).status_code,
                expected,
            )
            self.assertEqual(self.publish(run_id, "💀", auth).status_code, expected)
        self.assertEqual(
            self.client.get(
                "/api/graves", {"date": DAY.isoformat(), "floor": 2}
            ).status_code,
            401,
        )

    def test_previous_verifier_result_remains_valid_without_a_grave(self):
        run_id = self.submit(RESULT)
        self.assertEqual(self.publish(run_id, "💀").status_code, 409)
        self.assertEqual(
            self.client.get(f"/api/runs/{run_id}/grave", **self.owner).json(),
            {"can_publish": False, "grave": None},
        )
        ranks = self.client.get("/api/leaderboard", {"date": DAY.isoformat()}).json()
        self.assertEqual(
            ranks["runs"], [{"id": run_id, "date": DAY.isoformat(), **RESULT}]
        )

    def test_escape_is_ineligible(self):
        run_id = self.submit({**RESULT, "status": "escaped"})
        response = self.publish(run_id, "💀")
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json(), {"error": "grave_unavailable"})

    def test_only_exact_reactions_are_allowed_and_coordinates_are_rejected(self):
        run_id = self.submit({**RESULT, "death_position": {"x": 44, "y": 32}})
        for invalid in (
            "",
            "　 ",
            "Личный текст",
            "🕯",
            "⚔",
            "🛡",
            " 🕯️",
            "🕯️ ",
            "👀🔥",
            "👍",
            "😀" * 141,
            "line\n",
            "\ttext",
            "foo\u2028bar",
            "\ud800",
        ):
            with self.subTest(message=repr(invalid)):
                response = self.client.post(
                    f"/api/runs/{run_id}/grave",
                    json.dumps({"message": invalid}),
                    content_type="application/json",
                    **self.owner,
                )
                self.assertEqual(response.status_code, 422)
                self.assertEqual(response.json(), {"error": "invalid_message"})
        for invalid in (
            b'{"message":"a","message":"b"}',
            b'{"message":"ok","x":2}',
            b'{"message":"' + b"x" * 16_384 + b'"}',
        ):
            response = self.client.post(
                f"/api/runs/{run_id}/grave",
                invalid,
                content_type="application/json",
                **self.owner,
            )
            self.assertEqual(response.status_code, 400)
        for reaction in ("🕯️", "⚔️", "💀", "🔥", "🛡️", "👀"):
            with self.subTest(reaction=reaction):
                response = self.publish(run_id, reaction)
                self.assertEqual(response.status_code, 201)
                self.assertEqual(response.json()["message"], reaction)
                Grave.objects.filter(run_id=run_id).delete()

    def test_legacy_text_is_hidden_and_its_owner_can_publish_one_reaction(self):
        run_id = self.submit({**RESULT, "death_position": {"x": 44, "y": 32}})
        url = f"/api/runs/{run_id}/grave"
        inscription = "Личная надпись"
        legacy = Grave.objects.create(run_id=run_id, message=inscription)
        floor_query = {"date": DAY.isoformat(), "floor": 2}

        self.assertEqual(
            self.client.get(url, **self.owner).json(),
            {"can_publish": True, "grave": None},
        )
        self.assertEqual(
            self.client.get("/api/graves", floor_query, **self.reader).json()["graves"],
            [],
        )
        self.assertEqual(self.publish(run_id, "💀", self.reader).status_code, 404)
        invalid = self.publish(run_id, inscription)
        self.assertEqual(invalid.status_code, 422)
        self.assertEqual(invalid.json(), {"error": "invalid_message"})
        legacy.refresh_from_db()
        self.assertEqual(legacy.message, inscription)

        published = self.publish(run_id, "⚔️")
        self.assertEqual(published.status_code, 201)
        grave = published.json()
        self.assertEqual(grave["id"], legacy.pk)
        self.assertEqual(grave["message"], "⚔️")
        self.assertEqual(
            self.client.get(url, **self.owner).json(),
            {"can_publish": False, "grave": grave},
        )
        self.assertEqual(
            self.client.get("/api/graves", floor_query, **self.reader).json()["graves"],
            [grave],
        )
        self.assertEqual(self.publish(run_id, "⚔️").status_code, 200)
        conflict = self.publish(run_id, "💀")
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(conflict.json(), {"error": "grave_already_published"})
        self.assertEqual(Grave.objects.count(), 1)

    def test_floor_list_requires_known_day_and_valid_query(self):
        url = "/api/graves"
        for data in (
            {},
            {"date": DAY.isoformat(), "floor": 3},
            {"date": "2026-2-1", "floor": 2},
        ):
            self.assertEqual(self.client.get(url, data, **self.reader).status_code, 400)
        tomorrow = DAY + timedelta(days=1)
        self.assertEqual(
            self.client.get(
                url, {"date": tomorrow.isoformat(), "floor": 2}, **self.reader
            ).status_code,
            404,
        )

    def test_floor_list_limits_to_newest_hundred_matching_graves(self):
        other_day = Day.objects.create(date=DAY + timedelta(days=1), seed=1)
        runs = Run.objects.bulk_create(
            [
                Run(
                    day=day,
                    record=RECORD,
                    record_digest="a" * 64,
                    death_x=44,
                    death_y=32,
                    **{**RESULT, "depth": floor},
                )
                for day, floor in [(self.attempt.day, 2)] * 102
                + [(other_day, 2), (self.attempt.day, 1)]
            ]
        )
        graves = Grave.objects.bulk_create(
            [
                Grave(run=run, message="Личная надпись" if index == 101 else "🕯️")
                for index, run in enumerate(runs)
            ]
        )

        response = self.client.get(
            "/api/graves", {"date": DAY.isoformat(), "floor": 2}, **self.reader
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            [grave["id"] for grave in response.json()["graves"]],
            [grave.pk for grave in reversed(graves[1:101])],
        )
