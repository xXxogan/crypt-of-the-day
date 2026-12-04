import base64
import hmac
import re
from dataclasses import dataclass
from datetime import timedelta
from enum import Enum
from hashlib import sha256
from secrets import token_urlsafe
from uuid import UUID

import jwt
from django.conf import settings
from django.contrib.auth import get_user_model
from django.db import transaction
from django.utils import timezone

from .models import AuthSession, LoginThrottle, RefreshCredential

ACCESS_TTL = timedelta(minutes=15)
SESSION_TTL = timedelta(days=30)
RETRY_WINDOW = timedelta(seconds=60)
LOGIN_WINDOW = timedelta(minutes=1)
LOGIN_REQUEST_LIMIT = 10
ISSUER = "crypt-of-the-day"
AUDIENCE = "crypt-api"
TOKEN_PATTERN = re.compile(r"[A-Za-z0-9_-]{43}")
ACCESS_CLAIMS = ["sub", "sid", "iat", "exp", "iss", "aud"]


class RefreshFailure(Enum):
    EXPIRED = "session_expired"
    CONFLICT = "refresh_conflict"


@dataclass(frozen=True)
class RefreshGrant:
    session: AuthSession
    token: str


def signing_is_configured():
    return len(settings.AUTH_SIGNING_KEY.encode()) >= 32


def encode_access(session):
    now = timezone.now()
    expires_at = min(session.expires_at, now + ACCESS_TTL)
    return {
        "access_token": jwt.encode(
            {
                "sub": str(session.user_id),
                "sid": str(session.pk),
                "iat": now,
                "exp": expires_at,
                "iss": ISSUER,
                "aud": AUDIENCE,
            },
            settings.AUTH_SIGNING_KEY,
            algorithm="HS256",
        ),
        "expires_in": max(0, int(expires_at.timestamp()) - int(now.timestamp())),
        "account_id": str(session.user_id),
    }


def authenticate_request(request):
    scheme, _, raw = request.headers.get("Authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not raw or len(raw) > 4096:
        return None
    if not signing_is_configured():
        return None
    try:
        claims = jwt.decode(
            raw,
            settings.AUTH_SIGNING_KEY,
            algorithms=["HS256"],
            issuer=ISSUER,
            audience=AUDIENCE,
            options={"require": ACCESS_CLAIMS},
        )
        session_id = UUID(claims["sid"])
    except jwt.InvalidTokenError, TypeError, ValueError, AttributeError:
        return None
    session = (
        AuthSession.objects.select_related("user")
        .filter(
            pk=session_id,
            revoked_at__isnull=True,
            expires_at__gt=timezone.now(),
            user__is_active=True,
        )
        .first()
    )
    if session is None or str(session.user_id) != claims["sub"]:
        return None
    return session.user


@transaction.atomic
def start_session(user):
    if (
        not get_user_model()
        .objects.filter(pk=user.pk, password=user.password, is_active=True)
        .exists()
    ):
        return None
    session = AuthSession.objects.create(
        user=user, expires_at=timezone.now() + SESSION_TTL
    )
    token = token_urlsafe(32)
    RefreshCredential.objects.create(session=session, digest=_digest(token))
    return RefreshGrant(session, token)


@transaction.atomic
def rotate_refresh(token, operation_id):
    credential = _credential(token)
    now = timezone.now()
    if credential is None or not _active(credential.session, now):
        return RefreshFailure.EXPIRED
    session = credential.session
    operation = session.refresh_credentials.filter(rotation_id=operation_id).first()

    if credential.rotated_at is not None:
        return _retry_rotated(credential, token, operation_id, now)

    if operation is not None:
        if (
            operation.next_digest == credential.digest
            and now - operation.rotated_at < RETRY_WINDOW
        ):
            return RefreshGrant(session, token)
        return RefreshFailure.CONFLICT

    successor = _successor(token, operation_id)
    credential.rotated_at = now
    credential.rotation_id = operation_id
    credential.next_digest = _digest(successor)
    credential.save(update_fields=["rotated_at", "rotation_id", "next_digest"])
    RefreshCredential.objects.create(session=session, digest=credential.next_digest)
    return RefreshGrant(session, successor)


def _retry_rotated(credential, token, operation_id, now):
    session = credential.session
    if now - credential.rotated_at >= RETRY_WINDOW:
        AuthSession.objects.filter(pk=session.pk).update(revoked_at=now)
        return RefreshFailure.EXPIRED
    if credential.rotation_id != operation_id:
        return RefreshFailure.CONFLICT
    successor = _successor(token, operation_id)
    if (
        credential.next_digest == _digest(successor)
        and session.refresh_credentials.filter(
            digest=credential.next_digest, rotated_at__isnull=True
        ).exists()
    ):
        return RefreshGrant(session, successor)
    return RefreshFailure.CONFLICT


@transaction.atomic
def revoke_session(token):
    credential = _credential(token)
    if credential is not None:
        AuthSession.objects.filter(
            pk=credential.session_id, revoked_at__isnull=True
        ).update(revoked_at=timezone.now())


@transaction.atomic
def reserve_login(address):
    now = timezone.now()
    digest = sha256(address.encode()).hexdigest()
    LoginThrottle.objects.filter(window_start__lt=now - timedelta(days=1)).delete()
    request_window, _ = LoginThrottle.objects.get_or_create(
        address=digest, defaults={"window_start": now, "requests": 0}
    )
    if now - request_window.window_start >= LOGIN_WINDOW:
        request_window.window_start = now
        request_window.requests = 0
    if request_window.requests >= LOGIN_REQUEST_LIMIT:
        return False
    request_window.requests += 1
    request_window.save(update_fields=["window_start", "requests"])
    return True


def _digest(raw):
    return sha256(raw.encode("ascii")).hexdigest()


def _successor(raw, operation_id):
    # Derive a key for refresh rotation without using the JWT signing key directly.
    key = hmac.digest(settings.AUTH_SIGNING_KEY.encode(), b"crypt-refresh-v1", "sha256")
    successor = hmac.digest(key, raw.encode("ascii") + operation_id.bytes, "sha256")
    return base64.urlsafe_b64encode(successor).rstrip(b"=").decode("ascii")


def _credential(token):
    if token is None or TOKEN_PATTERN.fullmatch(token) is None:
        return None
    return (
        RefreshCredential.objects.select_related("session__user")
        .filter(digest=_digest(token))
        .first()
    )


def _active(session, now):
    return (
        session.revoked_at is None
        and now < session.expires_at
        and session.user.is_active
    )
