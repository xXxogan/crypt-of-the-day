from datetime import timedelta
from uuid import uuid4

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from . import codes, registration, sessions
from .models import AuthSession, PasswordChangeChallenge, VerifiedEmail

PURPOSE = "password_change"


def account(user):
    email = (
        VerifiedEmail.objects.filter(user=user).values_list("email", flat=True).first()
    )
    return {
        "email_verified": email is not None,
        "email_hint": "***@" + email.rsplit("@", 1)[1] if email else None,
        "password_change_enabled": bool(email and registration.mail_is_configured()),
    }


def _verified_email(user):
    email = (
        VerifiedEmail.objects.filter(user=user).values_list("email", flat=True).first()
    )
    if email is None:
        raise codes.CodeError("email_required", 409)
    return email


def _mail_for(user):
    email = _verified_email(user)
    if not registration.mail_is_configured():
        raise codes.CodeError("mail_unavailable", 503)
    return email


def _find(user, email, challenge_id, now):
    challenge = PasswordChangeChallenge.objects.filter(
        pk=challenge_id, user=user, email=email
    ).first()
    if challenge is None:
        raise codes.CodeError("invalid_code", 400)
    if now - challenge.sent_at >= registration.RETENTION:
        raise codes.CodeError("challenge_expired", 410)
    return challenge


def _reply(challenge, code):
    return {
        "challenge_id": str(challenge.pk),
        "expires_in": codes.CODE_TTL,
        "resend_after": codes.RESEND_DELAY,
        "delivery": codes.send_confirmation(challenge.email, code, purpose=PURPOSE),
    }


def _authenticated_user(request):
    user = sessions.authenticate_request(request)
    if user is None:
        raise codes.CodeError("authentication_required", 401)
    return user


def start(request, source):
    with codes.mail_slot():
        with transaction.atomic():
            user = _authenticated_user(request)
            email = _mail_for(user)
            now = timezone.now()
            registration.purge_expired(now)
            codes.reserve_send(email, source, PURPOSE, now)
            challenge_id = uuid4()
            code = codes.new_code()
            PasswordChangeChallenge.objects.filter(user=user).delete()
            challenge = PasswordChangeChallenge.objects.create(
                id=challenge_id,
                user=user,
                email=email,
                digest=codes.code_digest(PURPOSE, challenge_id, code),
                sent_at=now,
            )
        return _reply(challenge, code)


def resend(request, challenge_id, source):
    with codes.mail_slot():
        with transaction.atomic():
            user = _authenticated_user(request)
            email = _mail_for(user)
            now = timezone.now()
            challenge = _find(user, email, challenge_id, now)
            codes.reserve_send(email, source, PURPOSE, now)
            code = codes.replacement_code(challenge.digest, PURPOSE, challenge.pk)
            challenge.sent_at = now
            challenge.digest = codes.code_digest(PURPOSE, challenge.pk, code)
            challenge.attempts = 0
            challenge.save(update_fields=["sent_at", "digest", "attempts"])
        return _reply(challenge, code)


@transaction.atomic
def confirm(request, challenge_id, code, new_password):
    user = _authenticated_user(request)
    email = _verified_email(user)
    if len(settings.OTP_SIGNING_KEY.encode()) < 32:
        raise codes.CodeError("mail_unavailable", 503)
    now = timezone.now()
    challenge = _find(user, email, challenge_id, now)
    if now - challenge.sent_at >= timedelta(seconds=codes.CODE_TTL):
        raise codes.CodeError("challenge_expired", 410)
    if challenge.attempts >= codes.MAX_ATTEMPTS:
        raise codes.CodeError("code_attempts_exhausted", 429)
    if not codes.matches_code(challenge.digest, PURPOSE, challenge.pk, code):
        challenge.attempts += 1
        challenge.save(update_fields=["attempts"])
        if challenge.attempts >= codes.MAX_ATTEMPTS:
            return codes.CodeError("code_attempts_exhausted", 429)
        return codes.CodeError("invalid_code", 400)
    codes.validate_password(new_password)
    user.set_password(new_password)
    user.save(update_fields=["password"])
    AuthSession.objects.filter(user=user, revoked_at__isnull=True).update(
        revoked_at=now
    )
    challenge.delete()
    return None
