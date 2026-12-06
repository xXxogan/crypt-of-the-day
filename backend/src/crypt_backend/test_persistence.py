from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from datetime import date
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Barrier
from unittest import TestCase
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.db import connections
from django.db.migrations.executor import MigrationExecutor
from django.test import Client, override_settings

from .accounts.sessions import encode_access, start_session
from .models import Attempt, Day, Grave, Run

DAY = date(2026, 11, 24)
LEGACY_MIGRATION = ("crypt_backend", "0001_initial")
ATTEMPT_MIGRATION = ("crypt_backend", "0002_daily_attempts")
# Seed-zero campfire reference, and the same route with an extra wait at the entrance.
ROUTE = (
    "56666666666666670000000000000000000767666666656666666677955676666666666666666666566666667"
    "7077000000000000000122222222a"
)
LEGACY_RECORD = f"2:00000000:{ROUTE}"
RECORD = f"3:00000000:{ROUTE}"
OTHER_RECORD = f"3:00000000:8{ROUTE}"
RESULT = {
    "score": 205,
    "depth": 2,
    "kills": 1,
    "status": "escaped",
    "state_hash": "DAB6FA8F",
}
LEGACY_RESULT = {**RESULT, "state_hash": "9CF0E7FA"}
OTHER_RESULT = {**RESULT, "state_hash": "A931BA1A"}


class _FileDatabaseRouter:
    def __init__(self, alias):
        self.alias = alias

    def db_for_read(self, model, **hints):
        return self.alias

    def db_for_write(self, model, **hints):
        return self.alias


class PersistenceTests(TestCase):
    def setUp(self):
        directory = self.enterContext(TemporaryDirectory(prefix="crypt-db-test-"))
        alias = "persistence_" + uuid4().hex
        config = deepcopy(connections.settings["default"])
        config["NAME"] = str(Path(directory) / "runs.sqlite3")
        connections.settings[alias] = config
        self.addCleanup(connections.settings.pop, alias)
        self.connection = connections[alias]
        self.addCleanup(self._close_database, alias)
        self.enterContext(
            override_settings(
                DATABASE_ROUTERS=[_FileDatabaseRouter(alias)],
                AUTH_SIGNING_KEY="test-key-for-file-sqlite-regression-only",
            )
        )
        self.enterContext(patch("crypt_backend.views.utc_today", return_value=DAY))

    def _close_database(self, alias):
        self.connection.close()
        del connections[alias]

    def _migrate(self, targets=None):
        executor = MigrationExecutor(self.connection)
        return executor.migrate(targets or executor.loader.graph.leaf_nodes()).apps

    def _prepare_player(self):
        self._migrate()
        Day.objects.create(date=DAY, seed=0)
        player = get_user_model().objects.create_user("concurrent-player")
        grant = start_session(player)
        token = encode_access(grant.session)["access_token"]
        return {"HTTP_AUTHORIZATION": f"Bearer {token}"}

    def _post(self, path, payload, headers):
        return Client(HTTP_HOST="localhost").post(
            path, payload, content_type="application/json", **headers
        )

    def _parallel_posts(self, path, payloads, headers):
        start = Barrier(len(payloads), timeout=10)

        def send(payload):
            try:
                start.wait()
                return self._post(path, payload, headers)
            finally:
                connections[self.connection.alias].close()

        with ThreadPoolExecutor(max_workers=len(payloads)) as workers:
            return list(workers.map(send, payloads))

    def test_forward_migration_preserves_but_does_not_rank_the_old_run(self):
        old_apps = self._migrate([LEGACY_MIGRATION])
        old_days = old_apps.get_model("crypt_backend", "Day")
        old_runs = old_apps.get_model("crypt_backend", "Run")
        old_days.objects.create(date=DAY, seed=0, rules=2)
        original = old_runs.objects.create(
            id=42,
            day_id=DAY,
            record=LEGACY_RECORD,
            record_digest=sha256(LEGACY_RECORD.encode("ascii")).hexdigest(),
            **LEGACY_RESULT,
        )

        self._migrate()

        migrated = Run.objects.get()
        self.assertEqual(migrated.pk, original.pk)
        self.assertEqual(migrated.day_id, DAY)
        self.assertEqual(migrated.day.rules, 2)
        self.assertEqual(migrated.record, original.record)
        self.assertEqual(migrated.record_digest, original.record_digest)
        self.assertIsNone(migrated.attempt_id)
        self.assertIsNone(migrated.death_x)
        self.assertIsNone(migrated.death_y)
        response = Client(HTTP_HOST="localhost").get(
            "/api/leaderboard", {"date": DAY.isoformat()}
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "date": DAY.isoformat(),
                "runs": [],
            },
        )

    def test_existing_attempt_result_survives_grave_migration(self):
        old_apps = self._migrate([ATTEMPT_MIGRATION])
        user = old_apps.get_model("auth", "User").objects.create(
            username="earlier-player"
        )
        day = old_apps.get_model("crypt_backend", "Day").objects.create(
            date=DAY, seed=0, rules=2
        )
        attempt = old_apps.get_model("crypt_backend", "Attempt").objects.create(
            account_id=user.pk, day_id=day.pk, start_key=uuid4()
        )
        original = old_apps.get_model("crypt_backend", "Run").objects.create(
            day_id=day.pk,
            attempt_id=attempt.pk,
            record=LEGACY_RECORD,
            record_digest=sha256(LEGACY_RECORD.encode("ascii")).hexdigest(),
            **{**LEGACY_RESULT, "status": "dead"},
        )

        self._migrate()

        run = Run.objects.get(pk=original.pk)
        self.assertEqual(run.attempt_id, attempt.pk)
        self.assertEqual(run.record, LEGACY_RECORD)
        self.assertEqual(run.status, "dead")
        self.assertIsNone(run.death_x)
        self.assertIsNone(run.death_y)
        self.assertFalse(Grave.objects.exists())

    def test_parallel_grave_publications_keep_one_reaction_and_identifier(self):
        self._assert_parallel_grave_publications()

    def test_parallel_replacements_keep_the_legacy_grave_identifier(self):
        self._assert_parallel_grave_publications(legacy_message="Путь к лестнице")

    def _assert_parallel_grave_publications(self, legacy_message=None):
        headers = self._prepare_player()
        started = self._post(
            "/api/attempts",
            {"date": DAY.isoformat(), "start_key": str(uuid4())},
            headers,
        )
        attempt_id = started.json()["attempt"]["id"]
        coordinates = {"x": 44, "y": 32}
        with patch(
            "crypt_backend.views.verify_run",
            return_value={**RESULT, "status": "dead", "death_position": coordinates},
        ):
            result = self._post(
                "/api/runs", {"attempt_id": attempt_id, "record": RECORD}, headers
            )
        self.assertEqual(result.status_code, 201)
        run_id = result.json()["id"]
        legacy = (
            Grave.objects.create(run_id=run_id, message=legacy_message)
            if legacy_message is not None
            else None
        )
        payloads = [{"message": message} for message in ["🛡️", "🔥"] * 3]
        responses = self._parallel_posts(f"/api/runs/{run_id}/grave", payloads, headers)

        self.assertCountEqual(
            [response.status_code for response in responses],
            [201, 200, 200, 409, 409, 409],
        )
        grave = Grave.objects.get(run_id=run_id)
        if legacy is not None:
            self.assertEqual(grave.pk, legacy.pk)
        for payload, response in zip(payloads, responses, strict=True):
            if payload["message"] == grave.message:
                self.assertEqual(response.json()["id"], grave.pk)
            else:
                self.assertEqual(response.json(), {"error": "grave_already_published"})

    def test_parallel_starts_return_one_attempt_and_one_initialization_key(self):
        headers = self._prepare_player()
        payloads = [
            {"date": DAY.isoformat(), "start_key": str(uuid4())} for _ in range(6)
        ]

        responses = self._parallel_posts("/api/attempts", payloads, headers)

        self.assertCountEqual(
            [response.status_code for response in responses],
            [201, 200, 200, 200, 200, 200],
        )
        stored = Attempt.objects.get()
        for payload, response in zip(payloads, responses, strict=True):
            body = response.json()
            self.assertEqual(body["attempt"]["id"], str(stored.pk))
            self.assertEqual(
                body["can_initialize"], payload["start_key"] == str(stored.start_key)
            )
        self.assertEqual(
            sum(response.json()["can_initialize"] for response in responses), 1
        )

    def test_parallel_identical_and_contending_runs_share_one_result_row(self):
        headers = self._prepare_player()
        started = self._post(
            "/api/attempts",
            {"date": DAY.isoformat(), "start_key": str(uuid4())},
            headers,
        )
        self.assertEqual(started.status_code, 201)
        attempt_id = started.json()["attempt"]["id"]
        payloads = [
            {"attempt_id": attempt_id, "record": record}
            for record in [RECORD, OTHER_RECORD] * 3
        ]
        verification = Barrier(len(payloads), timeout=10)
        verified = {RECORD: RESULT, OTHER_RECORD: OTHER_RESULT}

        def verify(seed, rules, record):
            self.assertEqual((seed, rules), (0, 3))
            # Every worker observes that the attempt is still open before any write.
            verification.wait()
            return verified[record]

        with patch("crypt_backend.views.verify_run", side_effect=verify):
            responses = self._parallel_posts("/api/runs", payloads, headers)

        self.assertCountEqual(
            [response.status_code for response in responses],
            [201, 200, 200, 409, 409, 409],
        )
        stored = Run.objects.get()
        self.assertEqual(str(stored.attempt_id), attempt_id)
        result = {"id": stored.pk, "date": DAY.isoformat(), **verified[stored.record]}
        for payload, response in zip(payloads, responses, strict=True):
            if payload["record"] == stored.record:
                self.assertEqual(response.json(), result)
            else:
                self.assertEqual(response.status_code, 409)
                self.assertEqual(response.json(), {"error": "attempt_already_verified"})

        with patch("crypt_backend.views.verify_run") as verifier:
            retry = self._post(
                "/api/runs",
                {"attempt_id": attempt_id, "record": stored.record},
                headers,
            )
        self.assertEqual(retry.status_code, 200)
        self.assertEqual(retry.json(), result)
        verifier.assert_not_called()
