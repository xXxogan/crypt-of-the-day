from uuid import uuid4

from django.contrib.auth import get_user_model
from django.test import Client, TestCase, override_settings
from django.utils import timezone

from ..models import Attempt, Day, Grave, Run
from . import sessions
from .models import (
    AuthSession,
    PasswordChangeChallenge,
    RefreshCredential,
    RegistrationChallenge,
    VerifiedEmail,
)
from .test_registration import (
    EMAIL,
    PASSWORD,
    POLICY_VERSION,
    REGISTRATION_SETTINGS,
    post,
)


@override_settings(**REGISTRATION_SETTINGS)
class AccountDeletionTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user("player", password=PASSWORD)
        self.other = get_user_model().objects.create_user("other", password=PASSWORD)
        self.email = self.verify_email(self.user, EMAIL)
        self.other_email = self.verify_email(self.other, "other@example.test")
        self.access = self.login(self.client, self.email.email)

    @staticmethod
    def verify_email(user, email):
        return VerifiedEmail.objects.create(
            user=user,
            email=email,
            policy_version=POLICY_VERSION,
            consent_at=timezone.now(),
        )

    def login(self, client, email):
        response = post(client, "login", {"username": email, "password": PASSWORD})
        self.assertEqual(response.status_code, 200)
        return {"HTTP_AUTHORIZATION": "Bearer " + response.json()["access_token"]}

    def delete_account(self, password=PASSWORD, **headers):
        return post(self.client, "account/delete", {"password": password}, **headers)

    def test_requires_an_active_bearer_session_and_current_password(self):
        self.assertEqual(self.delete_account().status_code, 401)
        self.assertEqual(
            self.client.post(
                "/api/auth/account/delete",
                {"password": PASSWORD},
                content_type="application/json",
                **self.access,
            ).status_code,
            403,
        )
        wrong_password = self.delete_account("Wrong password", **self.access)
        self.assertEqual(wrong_password.status_code, 403)
        self.assertEqual(wrong_password.json(), {"error": "invalid_password"})
        self.assertFalse(wrong_password.cookies)
        self.assertEqual(post(self.client, "logout", {}).status_code, 204)
        self.assertEqual(self.delete_account(**self.access).status_code, 401)
        self.assertTrue(get_user_model().objects.filter(pk=self.user.pk).exists())
        self.assertTrue(VerifiedEmail.objects.filter(pk=self.email.pk).exists())

    def test_requires_an_exact_password_payload(self):
        for password in (None, "", 42, "a" * 1_025, "\ud800"):
            with self.subTest(password=password):
                response = self.delete_account(password, **self.access)
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.json(), {"error": "bad_payload"})
        response = post(
            self.client,
            "account/delete",
            {"password": PASSWORD, "account_id": self.other.pk},
            **self.access,
        )
        self.assertEqual(response.status_code, 400)
        self.assertTrue(get_user_model().objects.filter(pk=self.user.pk).exists())
        self.assertTrue(get_user_model().objects.filter(pk=self.other.pk).exists())

    def test_deletes_only_owner_and_cascades_through_runs_and_sessions(self):
        second_session = Client()
        second_access = self.login(second_session, self.email.email)
        other_client = Client()
        other_access = self.login(other_client, self.other_email.email)
        day = Day.objects.create(date=timezone.now().date(), seed=42)
        owner_records = self.create_records(self.user, self.email.email, day)
        other_records = self.create_records(self.other, self.other_email.email, day)
        owner_records.extend(AuthSession.objects.filter(user=self.user))
        owner_refresh = list(RefreshCredential.objects.filter(session__user=self.user))
        self.assertEqual(len(owner_refresh), 2)
        owner_records.extend(owner_refresh)

        response = self.delete_account(**self.access)
        self.assertEqual(response.status_code, 204)
        self.assertEqual(response["Cache-Control"], "no-store")
        cookie = response.cookies["crypt_refresh"]
        self.assertEqual(cookie["max-age"], 0)
        self.assertEqual(cookie["path"], "/api/auth")
        self.assertTrue(cookie["secure"])
        self.assertTrue(cookie["httponly"])

        for record in [*owner_records, self.email, self.user]:
            self.assertFalse(type(record).objects.filter(pk=record.pk).exists())
        for record in [*other_records, day, self.other_email, self.other]:
            self.assertTrue(type(record).objects.filter(pk=record.pk).exists())
        self.assertEqual(
            RefreshCredential.objects.filter(session__user=self.other).count(), 1
        )
        self.assertEqual(
            second_session.get("/api/auth/account", **second_access).status_code, 401
        )
        self.assertEqual(
            post(second_session, "refresh", {"refresh_id": str(uuid4())}).status_code,
            401,
        )
        self.assertEqual(
            other_client.get("/api/auth/account", **other_access).status_code, 200
        )
        self.assertEqual(self.delete_account(**self.access).status_code, 401)

    @staticmethod
    def create_records(user, email, day):
        attempt = Attempt.objects.create(account=user, day=day, start_key=uuid4())
        run = Run.objects.create(
            day=day,
            attempt=attempt,
            record="run",
            record_digest="digest",
            score=1,
            depth=1,
            kills=0,
            status="dead",
            state_hash="e32beffe",
            death_x=0,
            death_y=0,
        )
        grave = Grave.objects.create(run=run, message="Inscription")
        now = timezone.now()
        password_change = PasswordChangeChallenge.objects.create(
            user=user, email=email, digest="password-change-digest", sent_at=now
        )
        registration = RegistrationChallenge.objects.create(
            email=email,
            password_hash=user.password,
            policy_version=POLICY_VERSION,
            consent_at=now,
            digest="registration-digest",
            sent_at=now,
        )
        return [attempt, run, grave, password_change, registration]

    def test_invalid_password_attempts_use_ip_rate_limit(self):
        source = "198.51.100.10"
        for _attempt in range(sessions.LOGIN_REQUEST_LIMIT):
            response = self.delete_account(
                "Wrong password", REMOTE_ADDR=source, **self.access
            )
            self.assertEqual(response.status_code, 403)
        response = self.delete_account(REMOTE_ADDR=source, **self.access)
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.json(), {"error": "login_rate_limited"})
        self.assertEqual(
            response["Retry-After"], str(int(sessions.LOGIN_WINDOW.total_seconds()))
        )
        self.assertTrue(get_user_model().objects.filter(pk=self.user.pk).exists())
        self.assertEqual(
            self.delete_account(REMOTE_ADDR="198.51.100.11", **self.access).status_code,
            204,
        )

    @override_settings(WEB_ORIGINS={"https://game.example.test"})
    def test_cors_preflight_accepts_authentication_headers(self):
        response = self.client.options(
            "/api/auth/account/delete",
            HTTP_ORIGIN="https://game.example.test",
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST",
            HTTP_ACCESS_CONTROL_REQUEST_HEADERS="authorization,content-type,x-crypt-session",
        )
        self.assertEqual(response.status_code, 204)
        self.assertEqual(
            response["Access-Control-Allow-Origin"], "https://game.example.test"
        )
        self.assertEqual(response["Access-Control-Allow-Credentials"], "true")
        self.assertEqual(
            response["Access-Control-Allow-Headers"],
            "Authorization, Content-Type, X-Crypt-Session",
        )
