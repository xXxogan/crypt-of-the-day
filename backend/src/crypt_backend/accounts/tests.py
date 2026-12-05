from datetime import timedelta
from ipaddress import ip_network
from sqlite3 import SQLITE_BUSY
from sqlite3 import OperationalError as SQLiteOperationalError
from unittest.mock import patch
from uuid import uuid4

import jwt
from django.contrib.auth import get_user_model
from django.db import OperationalError
from django.http import JsonResponse
from django.test import (
    Client,
    RequestFactory,
    SimpleTestCase,
    TestCase,
    override_settings,
)
from django.urls import path
from django.utils import timezone

from . import sessions, views
from .client_addresses import client_address


def protected(request):
    user = sessions.authenticate_request(request)
    if user is None:
        return JsonResponse({"error": "authentication_required"}, status=401)
    return JsonResponse({"account_id": str(user.pk)})


urlpatterns = [
    path("api/auth/login", views.login),
    path("api/auth/refresh", views.refresh),
    path("api/auth/logout", views.logout),
    path("api/protected", protected),
]

COOKIE = "crypt_refresh"
AUTH_HEADER = {"HTTP_X_CRYPT_SESSION": "1"}
LOGIN = {"username": "test-player", "password": "temporary fixture passphrase"}
SIGNING_KEY = "test-signing-key-for-django-tests-only"


@override_settings(AUTH_TRUSTED_PROXY_NETWORKS=(ip_network("10.42.0.0/24"),))
class ClientAddressTests(SimpleTestCase):
    def test_uses_only_valid_addresses_from_trusted_ingress(self):
        for peer, header, expected in (
            ("203.0.113.2", "192.0.2.1", "203.0.113.2"),
            ("10.42.0.9", "192.0.2.1, 2001:0db8::3", "2001:db8::3"),
            ("10.42.0.9", "192.0.2.1, malformed", "10.42.0.9"),
            ("10.42.0.9", "", "10.42.0.9"),
            ("10.42.0.9", "::ffff:198.51.100.10", "198.51.100.10"),
        ):
            with self.subTest(peer=peer, header=header):
                request = RequestFactory().get(
                    "/", REMOTE_ADDR=peer, HTTP_X_FORWARDED_FOR=header
                )
                self.assertEqual(client_address(request), expected)


@override_settings(
    ROOT_URLCONF=__name__,
    AUTH_SIGNING_KEY=SIGNING_KEY,
    PASSWORD_HASHERS=["django.contrib.auth.hashers.MD5PasswordHasher"],
)
class AuthApiTests(TestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user(**LOGIN)

    def login(self):
        return self.client.post(
            "/api/auth/login", LOGIN, content_type="application/json", **AUTH_HEADER
        )

    @override_settings(AUTH_TRUSTED_PROXY_NETWORKS=(ip_network("10.42.0.0/24"),))
    def test_trusted_proxy_keeps_distinct_login_budgets(self):
        def login(client_address):
            return self.client.post(
                "/api/auth/login",
                LOGIN,
                content_type="application/json",
                REMOTE_ADDR="10.42.0.9",
                HTTP_X_FORWARDED_FOR=client_address,
                **AUTH_HEADER,
            )

        for _ in range(sessions.LOGIN_REQUEST_LIMIT):
            self.assertEqual(login("198.51.100.10").status_code, 200)
        self.assertEqual(login("192.0.2.1, 198.51.100.10").status_code, 429)
        self.assertEqual(login("198.51.100.11").status_code, 200)

    def refresh(self, refresh_id=None, client=None):
        return (client or self.client).post(
            "/api/auth/refresh",
            {"refresh_id": refresh_id or str(uuid4())},
            content_type="application/json",
            **AUTH_HEADER,
        )

    def protected(self, access_token):
        return self.client.get(
            "/api/protected", HTTP_AUTHORIZATION=f"Bearer {access_token}"
        )

    def test_login_returns_access_jwt_and_restricted_refresh_cookie(self):
        response = self.login()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response["Cache-Control"], "no-store")
        self.assertEqual(response.json()["account_id"], str(self.user.pk))
        self.assertEqual(response.json()["expires_in"], 900)
        self.assertNotIn("refresh_token", response.json())
        cookie = response.cookies[COOKIE]
        self.assertEqual(cookie["path"], "/api/auth")
        self.assertEqual(cookie["samesite"], "Strict")
        self.assertTrue(cookie["secure"])
        self.assertTrue(cookie["httponly"])
        self.assertFalse(cookie["domain"])
        self.assertEqual(
            self.protected(response.json()["access_token"]).status_code, 200
        )

    def test_rotation_survives_a_lost_response_without_rotating_twice(self):
        original = self.login().cookies[COOKIE].value
        refresh_id = str(uuid4())
        rotated = self.refresh(refresh_id)
        self.assertEqual(rotated.status_code, 200)
        replacement = rotated.cookies[COOKIE].value
        self.assertNotEqual(replacement, original)
        for sent in (original, replacement):
            retry = Client()
            retry.cookies[COOKIE] = sent
            repeat = self.refresh(refresh_id, client=retry)
            self.assertEqual(repeat.status_code, 200)
            self.assertEqual(repeat.cookies[COOKIE].value, replacement)
        conflict = Client()
        conflict.cookies[COOKIE] = original
        self.assertEqual(self.refresh(client=conflict).status_code, 409)
        self.assertEqual(self.refresh().status_code, 200)

    def test_logout_revokes_current_access_and_the_refresh_family(self):
        logged_in = self.login()
        old_refresh_token = logged_in.cookies[COOKIE].value
        rotated = self.refresh()
        response = self.client.post(
            "/api/auth/logout", {}, content_type="application/json", **AUTH_HEADER
        )
        self.assertEqual(response.status_code, 204)
        self.assertEqual(response.cookies[COOKIE]["max-age"], 0)
        self.assertEqual(
            self.protected(logged_in.json()["access_token"]).status_code, 401
        )
        self.assertEqual(
            self.protected(rotated.json()["access_token"]).status_code, 401
        )
        old = Client()
        old.cookies[COOKIE] = old_refresh_token
        self.assertEqual(self.refresh(client=old).status_code, 401)

    def test_expired_access_can_refresh_and_expired_session_cannot(self):
        response = self.login()
        access = response.json()["access_token"]
        payload = jwt.decode(
            access, SIGNING_KEY, algorithms=["HS256"], options={"verify_aud": False}
        )
        expired = jwt.encode(
            {**payload, "exp": timezone.now() - timedelta(seconds=1)}, SIGNING_KEY
        )
        self.assertEqual(self.protected(expired).status_code, 401)
        self.assertEqual(self.refresh().status_code, 200)
        sessions.AuthSession.objects.update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        denied = self.refresh()
        self.assertEqual(denied.status_code, 401)
        self.assertEqual(denied.json(), {"error": "session_expired"})
        self.assertEqual(denied.cookies[COOKIE]["max-age"], 0)

    def test_reuse_beyond_window_revokes_current_access(self):
        old = self.login().cookies[COOKIE].value
        rotated = self.refresh()
        sessions.RefreshCredential.objects.filter(rotated_at__isnull=False).update(
            rotated_at=timezone.now() - timedelta(seconds=61)
        )
        other_client = Client()
        other_client.cookies[COOKIE] = old
        self.assertEqual(self.refresh(client=other_client).status_code, 401)
        self.assertEqual(
            self.protected(rotated.json()["access_token"]).status_code, 401
        )

    def test_auth_routes_require_json_custom_header_and_allowed_origin(self):
        allowed = "http://localhost:8080"
        preflight = self.client.options(
            "/api/auth/login",
            HTTP_ORIGIN=allowed,
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST",
            HTTP_ACCESS_CONTROL_REQUEST_HEADERS="content-type,x-crypt-session",
        )
        self.assertEqual(preflight.status_code, 204)
        self.assertEqual(preflight["Access-Control-Allow-Credentials"], "true")
        self.assertEqual(preflight["Access-Control-Allow-Origin"], allowed)
        for kwargs in ({}, {**AUTH_HEADER, "HTTP_ORIGIN": "https://other.invalid"}):
            response = self.client.post(
                "/api/auth/login", LOGIN, content_type="application/json", **kwargs
            )
            self.assertEqual(response.status_code, 403)
            self.assertNotIn(COOKIE, response.cookies)

    def test_rate_limited_credentials_use_same_error_for_unknown_user(self):
        def invalid_login(username):
            return self.client.post(
                "/api/auth/login",
                {"username": username, "password": "invalid"},
                content_type="application/json",
                **AUTH_HEADER,
            )

        response = invalid_login("unknown")
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json(), invalid_login(LOGIN["username"]).json())
        for _ in range(8):
            self.assertEqual(invalid_login(LOGIN["username"]).status_code, 401)
        self.assertEqual(self.login().status_code, 429)

    def test_temporary_db_contention_preserves_refresh_cookie(self):
        initial = self.login().cookies[COOKIE].value
        sqlite_error = SQLiteOperationalError("database is locked")
        sqlite_error.sqlite_errorcode = SQLITE_BUSY
        unavailable = OperationalError("database is locked")
        unavailable.__cause__ = sqlite_error
        refresh_id = str(uuid4())
        with patch.object(sessions, "rotate_refresh", side_effect=unavailable):
            response = self.refresh(refresh_id)
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json(), {"error": "temporarily_unavailable"})
        self.assertEqual(self.client.cookies[COOKIE].value, initial)
        self.assertEqual(self.refresh(refresh_id).status_code, 200)
