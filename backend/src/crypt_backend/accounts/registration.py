from datetime import timedelta
from urllib.parse import urlsplit
from uuid import uuid4

from django.conf import settings
from django.contrib.auth import get_user_model
from django.contrib.auth.hashers import make_password, verify_password
from django.core.exceptions import ValidationError
from django.core.validators import validate_email
from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from . import codes
from .models import (
    EmailCodeSend,
    PasswordChangeChallenge,
    RegistrationChallenge,
    VerifiedEmail,
)
from .sessions import signing_is_configured

PURPOSE = "registration"
RETENTION = timedelta(days=1)
_LEGACY_LOGINS = Q(verifiedemail__isnull=True) | Q(
    verifiedemail__email_login_only=False
)


def canonical_email(raw):
    if not isinstance(raw, str):
        return None
    email = raw.strip()
    local, separator, domain = email.rpartition("@")
    if not separator or len(email) > 254:
        return None
    try:
        ascii_domain = domain.encode("idna").decode("ascii").lower()
        email = f"{local.casefold()}@{ascii_domain}"
        if len(email) > 254:
            return None
        email.encode("utf-8")
        validate_email(email)
    except UnicodeError, ValidationError:
        return None
    return email


def published_policy():
    version = settings.PRIVACY_POLICY_VERSION
    url = settings.PRIVACY_POLICY_URL
    try:
        parts = urlsplit(url)
        host = parts.hostname
    except ValueError:
        return None
    if (
        not 0 < len(version) <= 100
        or not host
        or parts.scheme != "https"
        or parts.username is not None
    ):
        return None
    return {"version": version, "url": url}


def enabled():
    return bool(
        settings.REGISTRATION_ENABLED
        and published_policy() is not None
        and signing_is_configured()
        and mail_is_configured()
    )


def mail_is_configured():
    return bool(
        len(settings.OTP_SIGNING_KEY.encode()) >= 32
        and settings.EMAIL_HOST
        and 0 < settings.EMAIL_PORT <= 65535
        and canonical_email(settings.DEFAULT_FROM_EMAIL) is not None
        and bool(settings.EMAIL_HOST_USER) == bool(settings.EMAIL_HOST_PASSWORD)
    )


def _validate_policy(version):
    if version != settings.PRIVACY_POLICY_VERSION:
        raise codes.CodeError("policy_changed", 409)


def _check_enabled():
    if not enabled():
        raise codes.CodeError("registration_disabled", 503)


def _reply(challenge, code):
    return {
        "challenge_id": str(challenge.pk),
        "expires_in": codes.CODE_TTL,
        "resend_after": codes.RESEND_DELAY,
        "delivery": codes.send_confirmation(challenge.email, code),
    }


def start(email, password, consent, version, source, *, nickname=""):
    _check_enabled()
    if consent is not True:
        raise codes.CodeError("consent_required", 400)
    _validate_policy(version)
    email = canonical_email(email)
    if email is None:
        raise codes.CodeError("invalid_email", 400)
    if not isinstance(nickname, str):
        raise codes.CodeError("invalid_nickname", 400)
    nickname = nickname.strip()
    if len(nickname) > 32 or any(
        ord(char) < 32 or 127 <= ord(char) <= 159 for char in nickname
    ):
        raise codes.CodeError("invalid_nickname", 400)
    try:
        nickname.encode("utf-8")
    except UnicodeError:
        raise codes.CodeError("invalid_nickname", 400) from None
    codes.validate_password(password)
    with codes.mail_slot():
        password_hash = make_password(password)
        code = codes.new_code()
        challenge_id = uuid4()
        with transaction.atomic():
            now = timezone.now()
            purge_expired(now)
            codes.reserve_send(email, source, PURPOSE, now)
            RegistrationChallenge.objects.filter(email=email).delete()
            challenge = RegistrationChallenge.objects.create(
                id=challenge_id,
                email=email,
                nickname=nickname,
                password_hash=password_hash,
                policy_version=version,
                consent_at=now,
                digest=codes.code_digest(PURPOSE, challenge_id, code),
                sent_at=now,
            )
        return _reply(challenge, code)


def resend(challenge_id, source):
    _check_enabled()
    with codes.mail_slot():
        with transaction.atomic():
            now = timezone.now()
            challenge = _find_challenge(challenge_id, now)
            _validate_policy(challenge.policy_version)
            codes.reserve_send(challenge.email, source, PURPOSE, now)
            code = codes.replacement_code(challenge.digest, PURPOSE, challenge.pk)
            challenge.sent_at = now
            challenge.digest = codes.code_digest(PURPOSE, challenge.pk, code)
            challenge.attempts = 0
            challenge.save(update_fields=["sent_at", "digest", "attempts"])
        return _reply(challenge, code)


def _find_challenge(challenge_id, now):
    challenge = RegistrationChallenge.objects.filter(pk=challenge_id).first()
    if challenge is None:
        raise codes.CodeError("invalid_code", 400)
    if now - challenge.sent_at >= RETENTION:
        raise codes.CodeError("challenge_expired", 410)
    return challenge


def _unavailable(email):
    if VerifiedEmail.objects.filter(email=email).exists():
        return True
    # SQLite's case-insensitive comparison covers ASCII only. Normalize the small
    # set of legacy usernames resembling email addresses with the same rule.
    legacy_names = (
        get_user_model()
        .objects.filter(_LEGACY_LOGINS, username__contains="@")
        .values_list("username", flat=True)
    )
    return any(
        canonical_email(username) == email for username in legacy_names.iterator()
    )


@transaction.atomic
def confirm(challenge_id, code):
    _check_enabled()
    now = timezone.now()
    challenge = _find_challenge(challenge_id, now)
    _validate_policy(challenge.policy_version)
    if now - challenge.sent_at >= timedelta(seconds=codes.CODE_TTL):
        raise codes.CodeError("challenge_expired", 410)
    if challenge.attempts >= codes.MAX_ATTEMPTS:
        raise codes.CodeError("code_attempts_exhausted", 429)
    if not codes.matches_code(challenge.digest, PURPOSE, challenge.pk, code):
        challenge.attempts += 1
        challenge.save(update_fields=["attempts"])
        # Return the error after committing the counter, rather than rolling it back.
        if challenge.attempts >= codes.MAX_ATTEMPTS:
            return codes.CodeError("code_attempts_exhausted", 429)
        return codes.CodeError("invalid_code", 400)
    if not _unavailable(challenge.email):
        user = get_user_model().objects.create(
            username=f"registered-{uuid4().hex}", password=challenge.password_hash
        )
        VerifiedEmail.objects.create(
            email=challenge.email,
            nickname=challenge.nickname,
            user=user,
            policy_version=challenge.policy_version,
            consent_at=challenge.consent_at,
            email_login_only=True,
        )
    challenge.delete()
    return None


def password_user(login, password):
    email = canonical_email(login)
    identity = (
        VerifiedEmail.objects.select_related("user").filter(email=email).first()
        if email
        else None
    )
    if identity is not None:
        user = identity.user
    else:
        user = get_user_model().objects.filter(_LEGACY_LOGINS, username=login).first()
    if user is None:
        make_password(password)
        return None
    valid, needs_upgrade = verify_password(password, user.password)
    if not valid or not user.is_active:
        return None
    if needs_upgrade:
        upgraded = make_password(password)
        if (
            not get_user_model()
            .objects.filter(pk=user.pk, password=user.password)
            .update(password=upgraded)
        ):
            return None
        user.password = upgraded
    return user


def purge_expired(now):
    RegistrationChallenge.objects.filter(sent_at__lte=now - RETENTION).delete()
    PasswordChangeChallenge.objects.filter(sent_at__lte=now - RETENTION).delete()
    EmailCodeSend.objects.filter(sent_at__lt=now - RETENTION).delete()
