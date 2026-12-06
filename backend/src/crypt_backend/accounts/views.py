import json
import re
from functools import partial, wraps
from sqlite3 import SQLITE_BUSY, SQLITE_LOCKED
from urllib.parse import urlsplit
from uuid import UUID

from django.conf import settings
from django.contrib.auth.hashers import verify_password
from django.db import OperationalError, transaction
from django.http import HttpResponse, JsonResponse, UnreadablePostError
from django.utils import timezone

from ..cors import local_cors
from . import password_change, registration, sessions
from .client_addresses import client_address
from .codes import CodeError
from .models import RegistrationChallenge, VerifiedEmail

COOKIE_NAME = "crypt_refresh"
COOKIE_PATH = "/api/auth"
MAX_BODY_BYTES = 4_096
PASSWORD_BODY_BYTES = 16_384
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}


def _auth_post(view, *, authorized=False):
    @local_cors("POST", credentials=True, authorized=authorized)
    @wraps(view)
    def wrapped(request):
        if request.headers.get("X-Crypt-Session") != "1":
            return _error("forbidden", 403)
        try:
            return view(request)
        except OperationalError as error:
            sqlite_code = getattr(error.__cause__, "sqlite_errorcode", 0)
            if (sqlite_code & 0xFF) not in {SQLITE_BUSY, SQLITE_LOCKED}:
                raise
            return _error("temporarily_unavailable", 503)

    return wrapped


_password_post = partial(_auth_post, authorized=True)


@_auth_post
def login(request):
    try:
        body = _read_json(request, {"username", "password"}, limit=PASSWORD_BODY_BYTES)
        username, password = body["username"], body["password"]
        if not isinstance(username, str) or not isinstance(password, str):
            raise ValueError
        if not 0 < len(username) <= 254 or not 0 < len(password) <= 1_024:
            raise ValueError
        if len(username) > 150 and registration.canonical_email(username) is None:
            raise ValueError
        username.encode("utf-8")
        password.encode("utf-8")
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)

    if not sessions.signing_is_configured():
        return _error("temporarily_unavailable", 503)
    if not sessions.reserve_login(client_address(request)):
        response = _error("login_rate_limited", 429)
        response["Retry-After"] = str(int(sessions.LOGIN_WINDOW.total_seconds()))
        return response
    user = registration.password_user(username, password)
    if user is None:
        return _error("invalid_credentials", 401)
    grant = sessions.start_session(user)
    if grant is None:
        return _error("invalid_credentials", 401)
    return _with_access(request, grant)


@local_cors("GET")
def registration_policy(request):
    response = JsonResponse(
        {
            "registration_enabled": registration.enabled(),
            "policy": registration.published_policy(),
        }
    )
    response["Cache-Control"] = "no-store"
    return response


@_auth_post
def register_start(request):
    try:
        body = _read_json(
            request,
            {"email", "password", "consent", "policy_version"},
            optional={"nickname"},
            limit=PASSWORD_BODY_BYTES,
        )
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    return _code_response(
        registration.start,
        body["email"],
        body["password"],
        body["consent"],
        body["policy_version"],
        client_address(request),
        nickname=body.get("nickname", ""),
    )


@_auth_post
def register_resend(request):
    try:
        body = _read_json(request, {"challenge_id"})
        challenge = _challenge_id(body["challenge_id"])
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    return _code_response(registration.resend, challenge, client_address(request))


@_auth_post
def register_confirm(request):
    try:
        body = _read_json(request, {"challenge_id", "code"})
        challenge = _challenge_id(body["challenge_id"])
        code = _confirmation_code(body["code"])
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    return _code_response(registration.confirm, challenge, code)


@local_cors("GET", authorized=True)
def account(request):
    user = sessions.authenticate_request(request)
    response = (
        JsonResponse(password_change.account(user))
        if user is not None
        else _error("authentication_required", 401)
    )
    response["Cache-Control"] = "no-store"
    return response


@_password_post
@transaction.atomic
def account_delete(request):
    user = sessions.authenticate_request(request)
    if user is None:
        return _error("authentication_required", 401)

    try:
        password = _read_json(request, {"password"}, limit=PASSWORD_BODY_BYTES)[
            "password"
        ]
        if not isinstance(password, str) or not 0 < len(password) <= 1_024:
            raise ValueError
        password.encode("utf-8")
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)

    if not sessions.reserve_login(client_address(request)):
        response = _error("login_rate_limited", 429)
        response["Retry-After"] = str(int(sessions.LOGIN_WINDOW.total_seconds()))
        response["Access-Control-Expose-Headers"] = "Retry-After"
        return response
    valid, _ = verify_password(password, user.password)
    if not valid:
        return _error("invalid_password", 403)

    email = (
        VerifiedEmail.objects.filter(user=user).values_list("email", flat=True).first()
    )
    if email:
        RegistrationChallenge.objects.filter(email=email).delete()
    user.delete()
    response = HttpResponse(status=204)
    _set_cookie(request, response, "", 0)
    return response


@_password_post
def password_start(request):
    try:
        _read_json(request, set())
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    return _code_response(password_change.start, request, client_address(request))


@_password_post
def password_resend(request):
    try:
        body = _read_json(request, {"challenge_id"})
        challenge = _challenge_id(body["challenge_id"])
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    return _code_response(
        password_change.resend, request, challenge, client_address(request)
    )


@_password_post
def password_confirm(request):
    try:
        body = _read_json(
            request, {"challenge_id", "code", "new_password"}, limit=PASSWORD_BODY_BYTES
        )
        challenge = _challenge_id(body["challenge_id"])
        code = _confirmation_code(body["code"])
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    response = _code_response(
        password_change.confirm, request, challenge, code, body["new_password"]
    )
    if response.status_code == 204:
        _set_cookie(request, response, "", 0)
    return response


def _confirmation_code(raw):
    if not isinstance(raw, str) or re.fullmatch(r"[0-9]{6}", raw) is None:
        raise ValueError
    return raw


def _challenge_id(raw):
    if not isinstance(raw, str):
        raise ValueError
    value = UUID(raw)
    if str(value) != raw or value.version != 4:
        raise ValueError
    return value


def _code_response(operation, *args, **kwargs):
    try:
        result = operation(*args, **kwargs)
    except CodeError as error:
        result = error
    if isinstance(result, CodeError):
        response = _error(result.code, result.status)
        if result.retry_after is not None:
            response["Retry-After"] = str(result.retry_after)
            response["Access-Control-Expose-Headers"] = "Retry-After"
        return response
    if result is None:
        return HttpResponse(status=204)
    return JsonResponse(result, status=202)


@_auth_post
def refresh(request):
    try:
        body = _read_json(request, {"refresh_id"})
        operation_id = UUID(body["refresh_id"])
        if str(operation_id) != body["refresh_id"] or operation_id.version != 4:
            raise ValueError
    except ValueError, TypeError, AttributeError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    if not sessions.signing_is_configured():
        return _error("temporarily_unavailable", 503)

    grant = sessions.rotate_refresh(request.COOKIES.get(COOKIE_NAME), operation_id)
    match grant:
        case sessions.RefreshFailure.EXPIRED:
            response = _error("session_expired", 401)
            _set_cookie(request, response, "", 0)
            return response
        case sessions.RefreshFailure.CONFLICT:
            return _error("refresh_conflict", 409)
        case _:
            return _with_access(request, grant)


@_auth_post
def logout(request):
    try:
        _read_json(request, set())
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    sessions.revoke_session(request.COOKIES.get(COOKIE_NAME))
    response = HttpResponse(status=204)
    _set_cookie(request, response, "", 0)
    return response


def _read_json(request, keys, *, optional=frozenset(), limit=MAX_BODY_BYTES):
    if request.content_type != "application/json":
        raise ValueError
    raw = request.read(limit + 1)
    if len(raw) > limit:
        raise ValueError
    body = json.loads(raw.decode("utf-8"), object_pairs_hook=_unique_keys)
    if not isinstance(body, dict) or not keys <= body.keys() <= keys | optional:
        raise ValueError
    return body


def _unique_keys(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError
    return obj


def _with_access(request, grant):
    response = JsonResponse(sessions.encode_access(grant.session))
    age = max(0, int((grant.session.expires_at - timezone.now()).total_seconds()))
    _set_cookie(request, response, grant.token, age)
    return response


def _set_cookie(request, response, token, age):
    host = urlsplit(f"//{request.get_host()}").hostname
    insecure_loopback = settings.AUTH_COOKIE_INSECURE and host in LOCAL_HOSTS
    response.set_cookie(
        COOKIE_NAME,
        token,
        max_age=age,
        path=COOKIE_PATH,
        secure=not insecure_loopback,
        httponly=True,
        samesite="Strict",
    )


def _error(code, status):
    return JsonResponse({"error": code}, status=status)
