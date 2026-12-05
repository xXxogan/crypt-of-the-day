import re
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from smtplib import SMTPDataError
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

from django.contrib.auth import get_user_model
from django.core import mail
from django.core.management import call_command
from django.db import connection, connections
from django.test import Client, TestCase, TransactionTestCase, override_settings
from django.utils import timezone

from . import codes, sessions
from .models import EmailCodeSend, RegistrationChallenge, VerifiedEmail

AUTH_HEADER = {"HTTP_X_CRYPT_SESSION": "1"}
EMAIL = "player@example.test"
PASSWORD = "Catacomb lantern at dawn"
POLICY_VERSION = "2026-12-03.1"
DATA = {
    "email": EMAIL.upper(),
    "password": PASSWORD,
    "consent": True,
    "policy_version": POLICY_VERSION,
}
REGISTRATION_SETTINGS = {
    "REGISTRATION_ENABLED": True,
    "PRIVACY_POLICY_VERSION": POLICY_VERSION,
    "PRIVACY_POLICY_URL": "https://example.test/privacy",
    "OTP_SIGNING_KEY": "otp" * 12,
    "AUTH_SIGNING_KEY": "jwt" * 12,
    "EMAIL_HOST": "smtp.example.test",
    "EMAIL_BACKEND": "django.core.mail.backends.locmem.EmailBackend",
    "DEFAULT_FROM_EMAIL": "no-reply@example.test",
    "PASSWORD_HASHERS": ["django.contrib.auth.hashers.MD5PasswordHasher"],
}


def post(client, route, payload, **headers):
    return client.post(
        f"/api/auth/{route}",
        payload,
        content_type="application/json",
        **(AUTH_HEADER | headers),
    )


def begin(client, **data):
    return post(client, "register/start", DATA | data)


def confirm(client, challenge, code):
    return post(client, "register/confirm", {"challenge_id": challenge, "code": code})


def last_code():
    return re.search(r"\b([0-9]{6})\b", mail.outbox[-1].body)[1]


@override_settings(**REGISTRATION_SETTINGS)
class RegistrationTests(TestCase):
    def test_international_domain_is_canonical_for_registration_and_login(self):
        long_label = "é" * 60
        invalid = begin(self.client, email=f"player@{long_label}.test")
        self.assertEqual(invalid.json(), {"error": "invalid_email"})
        self.assertFalse(mail.outbox)

        international = "player@bücher.test"
        canonical = "player@xn--bcher-kva.test"
        started = begin(self.client, email=international)
        self.assertEqual(started.status_code, 202)
        self.assertEqual(mail.outbox[-1].to, [canonical])
        self.assertEqual(begin(self.client, email=canonical).status_code, 429)
        self.assertEqual(
            confirm(
                self.client, started.json()["challenge_id"], last_code()
            ).status_code,
            204,
        )
        self.assertEqual(VerifiedEmail.objects.get().email, canonical)
        for email in (international, canonical):
            self.assertEqual(
                post(
                    self.client, "login", {"username": email, "password": PASSWORD}
                ).status_code,
                200,
            )

    def test_requires_current_policy_and_explicit_consent(self):
        policy = self.client.get("/api/auth/policy")
        self.assertEqual(
            policy.json(),
            {
                "registration_enabled": True,
                "policy": {
                    "version": POLICY_VERSION,
                    "url": "https://example.test/privacy",
                },
            },
        )
        self.assertEqual(policy["Cache-Control"], "no-store")
        for consent in (False, None, "true", 1):
            with self.subTest(consent=consent):
                response = begin(self.client, consent=consent)
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.json(), {"error": "consent_required"})
        outdated = begin(self.client, policy_version="earlier")
        self.assertEqual(outdated.status_code, 409)
        self.assertEqual(outdated.json(), {"error": "policy_changed"})
        self.assertFalse(mail.outbox)

    def test_code_with_leading_zero_activates_once(self):
        with patch("crypt_backend.accounts.codes.randbelow", return_value=4237):
            started = begin(self.client, nickname="  Искра  ")
        self.assertEqual(started.status_code, 202)
        self.assertEqual(started["Cache-Control"], "no-store")
        self.assertFalse(started.cookies)
        challenge = started.json()["challenge_id"]
        self.assertEqual(started.json()["delivery"], "accepted")
        self.assertEqual(last_code(), "004237")
        self.assertEqual(mail.outbox[-1].to, [EMAIL])
        self.assertFalse(get_user_model().objects.exists())

        early = post(self.client, "login", {"username": EMAIL, "password": PASSWORD})
        self.assertEqual(early.status_code, 401)

        completed = confirm(self.client, challenge, "004237")
        self.assertEqual(completed.status_code, 204)
        self.assertFalse(completed.cookies)
        self.assertNotEqual(confirm(self.client, challenge, "004237").status_code, 204)
        self.assertEqual(get_user_model().objects.count(), 1)

        login = post(
            self.client,
            "login",
            {"username": " " + EMAIL.upper() + " ", "password": PASSWORD},
        )
        self.assertEqual(login.status_code, 200)
        account = get_user_model().objects.get()
        self.assertEqual(VerifiedEmail.objects.get(user=account).nickname, "Искра")
        nickname = post(
            self.client, "login", {"username": "Искра", "password": PASSWORD}
        )
        self.assertEqual(nickname.status_code, 401)
        self.assertEqual(login.json()["account_id"], str(account.pk))
        self.assertIn("crypt_refresh", login.cookies)
        opaque = post(
            self.client, "login", {"username": account.username, "password": PASSWORD}
        )
        self.assertEqual(opaque.status_code, 401)

    def test_invalid_nickname_does_not_send_mail(self):
        for nickname in (False, "x" * 33, "first\nsecond", "\ud800"):
            with self.subTest(nickname=nickname):
                response = begin(self.client, nickname=nickname)
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.json(), {"error": "invalid_nickname"})
        self.assertFalse(mail.outbox)

    def test_resend_invalidates_code_and_wrong_code_limits_persist(self):
        now = timezone.now()
        with patch("crypt_backend.accounts.codes.randbelow", return_value=341):
            challenge = begin(self.client).json()["challenge_id"]
        payload = {"challenge_id": challenge}
        too_soon = post(self.client, "register/resend", payload)
        self.assertEqual(too_soon.status_code, 429)
        self.assertIn("Retry-After", too_soon)

        with (
            patch(
                "django.utils.timezone.now", return_value=now + timedelta(seconds=62)
            ),
            patch("crypt_backend.accounts.codes.randbelow", return_value=342),
        ):
            resent = post(self.client, "register/resend", payload)
            self.assertEqual(resent.status_code, 202)
            self.assertEqual(resent.json()["challenge_id"], challenge)
            self.assertEqual(last_code(), "000342")
            for _ in range(4):
                self.assertEqual(
                    confirm(self.client, challenge, "000341").status_code, 400
                )
            self.assertEqual(confirm(self.client, challenge, "000341").status_code, 429)
            self.assertEqual(confirm(self.client, challenge, "000342").status_code, 429)
        self.assertFalse(get_user_model().objects.exists())

    def test_resend_replaces_even_when_the_generator_repeats(self):
        now = timezone.now()
        with patch("crypt_backend.accounts.codes.randbelow", return_value=4237):
            challenge = begin(self.client).json()["challenge_id"]
            original = last_code()
            with patch(
                "django.utils.timezone.now", return_value=now + timedelta(seconds=62)
            ):
                resent = post(
                    self.client, "register/resend", {"challenge_id": challenge}
                )
                self.assertEqual(resent.status_code, 202)
                self.assertNotEqual(last_code(), original)
                self.assertEqual(
                    confirm(self.client, challenge, original).status_code, 400
                )
                self.assertEqual(
                    confirm(self.client, challenge, last_code()).status_code, 204
                )

    def test_busy_smtp_does_not_consume_the_send_budget(self):
        with codes.mail_slot():
            response = begin(self.client)
        self.assertEqual(response.json(), {"error": "mail_unavailable"})
        self.assertEqual(response.status_code, 503)
        self.assertFalse(RegistrationChallenge.objects.exists())
        self.assertFalse(EmailCodeSend.objects.exists())
        self.assertEqual(begin(self.client).status_code, 202)

    def test_cleanup_keeps_recent_challenges_and_counters(self):
        now = timezone.now()
        old = now - timedelta(days=2)
        with patch("django.utils.timezone.now", return_value=old):
            begin(self.client, email="older@example.test")
        # Issue a second address without invoking the start endpoint's cleanup.
        with patch("crypt_backend.accounts.registration.purge_expired"):
            begin(self.client, email="newer@example.test")
        self.assertEqual(RegistrationChallenge.objects.count(), 2)
        call_command("purge_registration")
        self.assertEqual(
            list(RegistrationChallenge.objects.values_list("email", flat=True)),
            ["newer@example.test"],
        )
        self.assertEqual(EmailCodeSend.objects.count(), 1)

    def test_stale_password_snapshot_does_not_open_a_session(self):
        user = get_user_model().objects.create_user("test-player", password=PASSWORD)
        changed = get_user_model().objects.get(pk=user.pk)
        changed.set_password("Another password in the crypt")
        changed.save(update_fields=["password"])
        self.assertIsNone(sessions.start_session(user))
        self.assertIsNotNone(sessions.start_session(changed))

    def test_confirmed_address_can_repeat_registration_without_changing_user(self):
        first = begin(self.client)
        self.assertEqual(
            confirm(self.client, first.json()["challenge_id"], last_code()).status_code,
            204,
        )
        original = VerifiedEmail.objects.get().user
        now = timezone.now() + timedelta(seconds=61)
        with patch("django.utils.timezone.now", return_value=now):
            duplicate = begin(self.client, password="Another password in the crypt")
            self.assertEqual(duplicate.status_code, 202)
            self.assertEqual(
                confirm(
                    self.client, duplicate.json()["challenge_id"], last_code()
                ).status_code,
                204,
            )
        self.assertEqual(get_user_model().objects.get().pk, original.pk)
        self.assertEqual(VerifiedEmail.objects.get().user.password, original.password)

    def test_expired_code_and_changed_policy_cannot_activate(self):
        now = timezone.now()
        challenge = begin(self.client).json()["challenge_id"]
        code = last_code()
        with patch(
            "django.utils.timezone.now", return_value=now + timedelta(minutes=16)
        ):
            self.assertEqual(confirm(self.client, challenge, code).status_code, 410)
        with override_settings(PRIVACY_POLICY_VERSION="new"):
            self.assertEqual(
                confirm(self.client, challenge, code).json(),
                {"error": "policy_changed"},
            )
        self.assertFalse(get_user_model().objects.exists())

    def test_smtp_timeout_leaves_retry_available(self):
        with patch(
            "django.core.mail.send_mail",
            side_effect=SMTPDataError(451, b"mail rejected"),
        ):
            response = begin(self.client)
        self.assertEqual(response.status_code, 202)
        self.assertEqual(response.json()["delivery"], "retry")
        self.assertEqual(response.json()["resend_after"], 60)
        challenge = response.json()["challenge_id"]
        now = timezone.now() + timedelta(seconds=61)
        with patch("django.utils.timezone.now", return_value=now):
            again = post(self.client, "register/resend", {"challenge_id": challenge})
            self.assertEqual(again.status_code, 202)
            self.assertEqual(again.json()["delivery"], "accepted")

    def test_reserved_legacy_login_cannot_be_taken_over(self):
        user = get_user_model().objects.create_user(EMAIL, password="original password")
        started = begin(self.client)
        self.assertEqual(started.status_code, 202)
        self.assertEqual(mail.outbox[-1].to, [EMAIL])
        self.assertEqual(
            confirm(
                self.client, started.json()["challenge_id"], last_code()
            ).status_code,
            204,
        )
        self.assertEqual(get_user_model().objects.count(), 1)
        user.refresh_from_db()
        self.assertTrue(user.check_password("original password"))
        self.assertEqual(
            post(
                self.client,
                "login",
                {"username": EMAIL, "password": "original password"},
            ).json()["account_id"],
            str(user.pk),
        )

    def test_new_start_cannot_bypass_daily_budget(self):
        now = timezone.now().replace(hour=1, minute=0)
        for index in range(10):
            with patch(
                "django.utils.timezone.now",
                return_value=now + timedelta(minutes=2 * index),
            ):
                self.assertEqual(begin(self.client).status_code, 202)
        with patch(
            "django.utils.timezone.now", return_value=now + timedelta(minutes=21)
        ):
            throttled = begin(self.client, email=EMAIL.lower())
            self.assertEqual(throttled.status_code, 429)
            self.assertIn("Retry-After", throttled)
        self.assertEqual(len(mail.outbox), 10)

    def test_disabled_registration_keeps_login(self):
        player = get_user_model().objects.create_user("test-player", password=PASSWORD)
        with override_settings(REGISTRATION_ENABLED=False):
            self.assertFalse(
                self.client.get("/api/auth/policy").json()["registration_enabled"]
            )
            self.assertEqual(begin(self.client).status_code, 503)
            reply = post(
                self.client,
                "login",
                {"username": player.username, "password": PASSWORD},
            )
            self.assertEqual(reply.json()["account_id"], str(player.pk))
        self.assertFalse(mail.outbox)

    def test_refuses_foreign_browser_origins(self):
        result = post(
            self.client, "register/start", DATA, HTTP_ORIGIN="https://other.invalid"
        )
        self.assertEqual(result.status_code, 403)
        self.assertFalse(mail.outbox)

    def test_unknown_challenge_cannot_confirm_or_resend(self):
        challenge = str(uuid4())
        self.assertEqual(confirm(self.client, challenge, "004237").status_code, 400)
        self.assertEqual(
            post(
                self.client, "register/resend", {"challenge_id": challenge}
            ).status_code,
            400,
        )


@override_settings(**REGISTRATION_SETTINGS)
class RegistrationTransactionTests(TransactionTestCase):
    def test_parallel_registration_keeps_one_account(self):
        challenge = begin(Client()).json()["challenge_id"]
        code = last_code()
        start = Barrier(4, timeout=5)

        def finish(_):
            try:
                start.wait()
                return confirm(Client(), challenge, code).status_code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=4) as threads:
            statuses = list(threads.map(finish, range(4)))
        self.assertEqual(statuses.count(204), 1)
        # A local in-memory SQLite fixture may return a transient lock during contention.
        self.assertTrue(set(statuses) <= {204, 400, 503}, statuses)
        self.assertEqual(get_user_model().objects.count(), 1)
        self.assertEqual(VerifiedEmail.objects.count(), 1)

    def test_delivery_runs_after_otp_commit(self):
        self.assertFalse(connection.in_atomic_block)

        def deliver(*args, **kwargs):
            self.assertFalse(connection.in_atomic_block)
            self.assertFalse(get_user_model().objects.exists())
            return 1

        with patch("django.core.mail.send_mail", side_effect=deliver):
            self.assertEqual(begin(Client()).status_code, 202)
