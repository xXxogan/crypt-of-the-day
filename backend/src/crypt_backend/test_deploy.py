import os
import runpy
from pathlib import Path
from unittest.mock import patch

from django.core.exceptions import ImproperlyConfigured
from django.db import OperationalError
from django.test import SimpleTestCase, TestCase


class ProductionSettingsTests(SimpleTestCase):
    env = {
        "CRYPT_PUBLIC_HOST": "crypt.example.test",
        "CRYPT_DJANGO_SECRET_KEY": "test-key-not-for-deployments-00001111222233334444555566667777",
        "CRYPT_AUTH_SIGNING_KEY": "test-signing-key-only-00001111222233334444",
        "CRYPT_DB_PATH": "/data/game.sqlite3",
        "CRYPT_VERIFIER_EXECUTABLE": "/usr/local/bin/crypt-verify",
        "CRYPT_AUTH_COOKIE_INSECURE": "1",
    }

    def settings(self, **overrides):
        with patch.dict(os.environ, self.env | overrides, clear=True):
            return runpy.run_module("crypt_backend.settings_deploy")

    def test_smtp_supports_implicit_tls_on_the_mail_ru_port(self):
        settings_file = str(Path(__file__).with_name("settings.py"))
        with patch.dict(os.environ, {"CRYPT_SMTP_SSL": "1"}, clear=True):
            ssl = runpy.run_path(settings_file)
        with patch.dict(os.environ, {}, clear=True):
            starttls = runpy.run_path(settings_file)
        self.assertTrue(ssl["EMAIL_USE_SSL"])
        self.assertFalse(ssl["EMAIL_USE_TLS"])
        self.assertEqual(ssl["EMAIL_PORT"], 465)

        self.assertFalse(starttls["EMAIL_USE_SSL"])
        self.assertTrue(starttls["EMAIL_USE_TLS"])
        self.assertEqual(starttls["EMAIL_PORT"], 587)

    def test_public_settings_limit_host_and_keep_session_cookie_secure(self):
        deployed = self.settings()
        self.assertEqual(deployed["ALLOWED_HOSTS"], ["crypt.example.test"])
        self.assertEqual(deployed["WEB_ORIGINS"], {"https://crypt.example.test"})
        self.assertFalse(deployed["AUTH_COOKIE_INSECURE"])
        self.assertEqual(deployed["SECRET_KEY"], self.env["CRYPT_DJANGO_SECRET_KEY"])
        self.assertIsNone(deployed["SECURE_PROXY_SSL_HEADER"])
        self.assertEqual(
            self.settings(CRYPT_TRUST_PROXY_HTTPS="1")["SECURE_PROXY_SSL_HEADER"],
            ("HTTP_X_FORWARDED_PROTO", "https"),
        )

    def test_rejects_missing_secrets_unscoped_hosts_and_relative_paths(self):
        for field, value in (
            ("CRYPT_DJANGO_SECRET_KEY", ""),
            ("CRYPT_AUTH_SIGNING_KEY", "short"),
            ("CRYPT_PUBLIC_HOST", "*"),
            ("CRYPT_PUBLIC_HOST", "https://crypt.example.test"),
            ("CRYPT_DB_PATH", "game.sqlite3"),
            ("CRYPT_VERIFIER_EXECUTABLE", "verify"),
        ):
            with self.subTest(field=field, value=value):
                with self.assertRaisesMessage(ImproperlyConfigured, field):
                    self.settings(**{field: value})


class HealthTests(TestCase):
    def test_reads_schema_without_issuing_a_daily_seed(self):
        with patch("crypt_backend.views._issue_day") as issue_day:
            response = self.client.get("/healthz")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"status": "ok"})
        issue_day.assert_not_called()

    def test_reports_database_unavailable(self):
        with patch(
            "crypt_backend.views.Day.objects.exists", side_effect=OperationalError
        ):
            response = self.client.get("/healthz")
        self.assertEqual(response.status_code, 503)
