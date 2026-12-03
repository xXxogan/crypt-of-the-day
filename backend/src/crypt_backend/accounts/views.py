import json
from functools import wraps
from sqlite3 import SQLITE_BUSY, SQLITE_LOCKED
from urllib.parse import urlsplit
from uuid import UUID

from django.conf import settings
from django.contrib.auth import authenticate
from django.db import OperationalError
from django.http import HttpResponse, JsonResponse, UnreadablePostError
from django.utils import timezone

from ..cors import local_cors
from . import sessions

COOKIE_NAME = "crypt_refresh"
COOKIE_PATH = "/api/auth"
MAX_BODY_BYTES = 4_096
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}


def _auth_post(view):
    @local_cors("POST", credentials=True)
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


@_auth_post
def login(request):
    try:
        body = _read_json(request, {"username", "password"})
        username, password = body["username"], body["password"]
        if not isinstance(username, str) or not isinstance(password, str):
            raise ValueError
        if not 0 < len(username) <= 150 or not 0 < len(password) <= 1_024:
            raise ValueError
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)

    if not sessions.signing_is_configured():
        return _error("temporarily_unavailable", 503)
    if not sessions.reserve_login(request.META.get("REMOTE_ADDR", "")):
        response = _error("login_rate_limited", 429)
        response["Retry-After"] = str(int(sessions.LOGIN_WINDOW.total_seconds()))
        return response
    user = authenticate(request=request, username=username, password=password)
    if user is None:
        return _error("invalid_credentials", 401)
    return _with_access(request, sessions.start_session(user))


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


def _read_json(request, keys):
    if request.content_type != "application/json":
        raise ValueError
    raw = request.read(MAX_BODY_BYTES + 1)
    if len(raw) > MAX_BODY_BYTES:
        raise ValueError
    body = json.loads(raw.decode("utf-8"), object_pairs_hook=_unique_keys)
    if not isinstance(body, dict) or body.keys() != keys:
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
