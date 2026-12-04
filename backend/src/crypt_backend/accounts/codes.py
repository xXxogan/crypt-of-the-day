import hmac
import math
from contextlib import contextmanager
from datetime import timedelta
from secrets import randbelow
from smtplib import SMTPException
from threading import BoundedSemaphore

from django.conf import settings
from django.core import mail

from .models import EmailCodeSend

CODE_TTL = 900
RESEND_DELAY = 60
MAX_ATTEMPTS = 5
MAX_DAILY = 10
SOURCE_WINDOW = timedelta(minutes=10)
SOURCE_LIMIT = 60
_slot = BoundedSemaphore(1)


class CodeError(Exception):
    def __init__(self, code, status, *, retry_after=None):
        super().__init__(code)
        self.code = code
        self.status = status
        self.retry_after = retry_after


@contextmanager
def mail_slot():
    if not _slot.acquire(blocking=False):
        raise CodeError("mail_unavailable", 503)
    try:
        yield
    finally:
        _slot.release()


def new_code():
    return f"{randbelow(1_000_000):06d}"


def _digest(value):
    return hmac.digest(
        settings.OTP_SIGNING_KEY.encode(), value.encode(), "sha256"
    ).hex()


def code_digest(purpose, challenge_id, code):
    return _digest(f"code:{purpose}:{challenge_id}:{code}")


def matches_code(stored, purpose, challenge_id, code):
    return hmac.compare_digest(stored, code_digest(purpose, challenge_id, code))


def replacement_code(stored, purpose, challenge_id):
    code = new_code()
    if matches_code(stored, purpose, challenge_id, code):
        # A resend must invalidate the previous digits, even when RNG repeats.
        code = f"{(int(code) + 1 + randbelow(999_999)) % 1_000_000:06d}"
    return code


def reserve_send(email, source, purpose, now):
    recipient = _digest(f"recipient:{email}")
    source_digest = _digest(f"source:{source}")
    daily_start = now.replace(hour=0, minute=0, second=0, microsecond=0)
    cooldown_start = now - timedelta(seconds=RESEND_DELAY)
    window_start = now - SOURCE_WINDOW
    sends = EmailCodeSend.objects.filter(recipient_digest=recipient, purpose=purpose)
    last = sends.filter(sent_at__gt=cooldown_start).order_by("-sent_at").first()
    if last is not None:
        remaining = (last.sent_at - cooldown_start).total_seconds()
        raise CodeError("mail_rate_limited", 429, retry_after=math.ceil(remaining))
    if sends.filter(sent_at__gte=daily_start).count() >= MAX_DAILY:
        remaining = (daily_start + timedelta(days=1) - now).total_seconds()
        raise CodeError("mail_rate_limited", 429, retry_after=math.ceil(remaining))
    if (
        EmailCodeSend.objects.filter(
            source_digest=source_digest, sent_at__gt=window_start
        ).count()
        >= SOURCE_LIMIT
    ):
        raise CodeError(
            "mail_rate_limited", 429, retry_after=int(SOURCE_WINDOW.total_seconds())
        )
    EmailCodeSend.objects.create(
        recipient_digest=recipient,
        source_digest=source_digest,
        purpose=purpose,
        sent_at=now,
    )


def validate_password(password):
    if not isinstance(password, str) or not 8 <= len(password) <= 1024:
        raise CodeError("invalid_password", 400)
    try:
        password.encode("utf-8")
    except UnicodeError:
        raise CodeError("invalid_password", 400) from None


def send_confirmation(email, code, *, purpose="registration"):
    subject = (
        "Склеп дня — смена пароля / Change your password"
        if purpose == "password_change"
        else "Склеп дня — подтверждение почты / Confirm your email"
    )
    try:
        sent = mail.send_mail(
            subject,
            f"Код подтверждения / Confirmation code: {code}\n\nДействует 15 минут. / Expires in 15 minutes.",
            None,
            [email],
        )
    except OSError, SMTPException:
        return "retry"
    return "accepted" if sent == 1 else "retry"
