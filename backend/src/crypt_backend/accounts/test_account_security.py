from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.db import connections
from django.test import Client, TestCase, TransactionTestCase, override_settings
from django.utils import timezone

from . import codes, sessions
from .models import VerifiedEmail
from .test_registration import (
    EMAIL,
    PASSWORD,
    POLICY_VERSION,
    REGISTRATION_SETTINGS,
    begin,
    last_code,
    post,
)

NEW_PASSWORD = "A new lantern in the catacomb"


@override_settings(**(REGISTRATION_SETTINGS | {"REGISTRATION_ENABLED": False}))
class AccountSecurityTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user("player", password=PASSWORD)
        VerifiedEmail.objects.create(
            user=self.user,
            email=EMAIL,
            policy_version=POLICY_VERSION,
            consent_at=timezone.now(),
            email_login_only=True,
        )
        self.access = self.login(self.client)

    def login(self, client):
        response = post(client, "login", {"username": EMAIL, "password": PASSWORD})
        return {"HTTP_AUTHORIZATION": "Bearer " + response.json()["access_token"]}

    def start(self):
        response = post(self.client, "password/start", {}, **self.access)
        self.assertEqual(response.status_code, 202)
        return response.json()["challenge_id"]

    def confirm(self, challenge, code, **access):
        return post(
            self.client,
            "password/confirm",
            {"challenge_id": challenge, "code": code, "new_password": NEW_PASSWORD},
            **access,
        )

    def test_requires_verified_email_and_bearer(self):
        self.assertEqual(self.client.get("/api/auth/account").status_code, 401)
        self.assertEqual(post(self.client, "password/start", {}).status_code, 401)
        response = self.client.get("/api/auth/account", **self.access)
        self.assertEqual(response["Cache-Control"], "no-store")
        self.assertTrue(response.json()["password_change_enabled"])
        self.assertNotIn(EMAIL, str(response.json()))
        VerifiedEmail.objects.all().delete()
        response = self.client.get("/api/auth/account", **self.access)
        self.assertEqual(
            response.json(),
            {
                "email_verified": False,
                "email_hint": None,
                "password_change_enabled": False,
            },
        )
        response = post(self.client, "password/start", {}, **self.access)
        self.assertEqual(
            (response.status_code, response.json()["error"]), (409, "email_required")
        )

    def test_changes_password_and_revokes_every_session_including_rotated_refresh(self):
        other = Client()
        other_access = self.login(other)
        stale_user = self.user
        refreshed = post(other, "refresh", {"refresh_id": str(uuid4())})
        self.assertEqual(refreshed.status_code, 200)
        with patch("crypt_backend.accounts.codes.randbelow", return_value=421):
            challenge = self.start()
        self.assertEqual(last_code(), "000421")
        response = self.confirm(challenge, last_code(), **self.access)
        self.assertEqual(response.status_code, 204)
        self.assertEqual(response.cookies["crypt_refresh"]["max-age"], 0)
        self.assertEqual(
            self.client.get("/api/auth/account", **self.access).status_code, 401
        )
        self.assertEqual(
            other.get("/api/auth/account", **other_access).status_code, 401
        )
        self.assertEqual(
            post(other, "refresh", {"refresh_id": str(uuid4())}).status_code, 401
        )
        self.assertIsNone(sessions.start_session(stale_user))
        for password, status in ((PASSWORD, 401), (NEW_PASSWORD, 200)):
            response = post(
                self.client, "login", {"username": EMAIL, "password": password}
            )
            self.assertEqual(response.status_code, status)

    @override_settings(REGISTRATION_ENABLED=True)
    def test_challenges_are_bound_to_owner_address_and_purpose(self):
        registration = begin(self.client).json()["challenge_id"]
        wrong_purpose = self.confirm(registration, last_code(), **self.access)
        self.assertEqual(wrong_purpose.status_code, 400)
        challenge = self.start()
        code = last_code()
        other = get_user_model().objects.create_user("other", password=PASSWORD)
        VerifiedEmail.objects.create(
            user=other,
            email="other@example.test",
            policy_version=POLICY_VERSION,
            consent_at=timezone.now(),
        )
        grant = sessions.start_session(other)
        access = {
            "HTTP_AUTHORIZATION": "Bearer "
            + sessions.encode_access(grant.session)["access_token"]
        }
        self.assertEqual(self.confirm(challenge, code, **access).status_code, 400)
        self.assertEqual(
            post(
                self.client, "password/resend", {"challenge_id": challenge}, **access
            ).status_code,
            400,
        )
        VerifiedEmail.objects.filter(user=self.user).update(
            email="different@example.test"
        )
        self.assertEqual(self.confirm(challenge, code, **self.access).status_code, 400)

    def test_resend_limits_and_replaces_code_after_exhaustion(self):
        challenge = self.start()
        code = last_code()
        wrong = "123456" if code != "123456" else "654321"
        for attempt in range(codes.MAX_ATTEMPTS):
            response = self.confirm(challenge, wrong, **self.access)
            self.assertEqual(
                response.status_code, 429 if attempt == codes.MAX_ATTEMPTS - 1 else 400
            )
        self.assertEqual(self.confirm(challenge, code, **self.access).status_code, 429)
        payload = {"challenge_id": challenge}
        response = post(self.client, "password/resend", payload, **self.access)
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response["Retry-After"], "60")
        later = timezone.now() + timedelta(seconds=codes.RESEND_DELAY + 1)
        with patch(
            "crypt_backend.accounts.password_change.timezone.now", return_value=later
        ):
            response = post(self.client, "password/resend", payload, **self.access)
            self.assertEqual(response.status_code, 202)
            self.assertNotEqual(last_code(), code)
            self.assertEqual(
                self.confirm(challenge, code, **self.access).status_code, 400
            )
            self.assertEqual(
                self.confirm(challenge, last_code(), **self.access).status_code, 204
            )

    def test_long_unicode_password_can_be_used_to_sign_in(self):
        challenge = self.start()
        password = "🔑" * 1024
        response = post(
            self.client,
            "password/confirm",
            {"challenge_id": challenge, "code": last_code(), "new_password": password},
            **self.access,
        )
        self.assertEqual(response.status_code, 204)
        self.assertEqual(
            post(
                self.client, "login", {"username": EMAIL, "password": password}
            ).status_code,
            200,
        )


@override_settings(**REGISTRATION_SETTINGS)
class PasswordChangeConcurrencyTests(TransactionTestCase):
    def test_refresh_racing_with_password_change_cannot_leave_a_valid_session(self):
        user = get_user_model().objects.create_user("player", password=PASSWORD)
        VerifiedEmail.objects.create(
            user=user,
            email=EMAIL,
            policy_version=POLICY_VERSION,
            consent_at=timezone.now(),
        )
        login = {"username": EMAIL, "password": PASSWORD}
        changer, rotating = Client(), Client()
        access = post(changer, "login", login).json()["access_token"]
        refresh_login = post(rotating, "login", login)
        headers = {"HTTP_AUTHORIZATION": "Bearer " + access}
        started = post(changer, "password/start", {}, **headers)
        payload = {
            "challenge_id": started.json()["challenge_id"],
            "code": last_code(),
            "new_password": NEW_PASSWORD,
        }
        operation = {"refresh_id": str(uuid4())}
        barrier = Barrier(2, timeout=5)

        def finish(client, route, data, **headers):
            try:
                barrier.wait()
                return post(client, route, data, **headers)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as threads:
            change_future = threads.submit(
                finish, changer, "password/confirm", payload, **headers
            )
            refresh_future = threads.submit(finish, rotating, "refresh", operation)
            change, refresh = change_future.result(), refresh_future.result()
        if change.status_code == 503:
            change = post(changer, "password/confirm", payload, **headers)
        self.assertEqual(change.status_code, 204)
        self.assertIn(refresh.status_code, {200, 401, 503})
        if refresh.status_code == 200:
            access = refresh.json()["access_token"]
            rejected = rotating.get(
                "/api/auth/account", HTTP_AUTHORIZATION="Bearer " + access
            )
            self.assertEqual(rejected.status_code, 401)
        self.assertEqual(post(rotating, "refresh", operation).status_code, 401)
        rotating.cookies["crypt_refresh"] = refresh_login.cookies["crypt_refresh"]
        self.assertEqual(post(rotating, "refresh", operation).status_code, 401)
