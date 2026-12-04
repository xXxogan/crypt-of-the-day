from uuid import uuid4

from django.conf import settings
from django.db import models
from django.db.models import Q


class AuthSession(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4, editable=False)
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    expires_at = models.DateTimeField()
    revoked_at = models.DateTimeField(null=True)


class RefreshCredential(models.Model):
    digest = models.CharField(primary_key=True, max_length=64)
    session = models.ForeignKey(
        AuthSession, on_delete=models.CASCADE, related_name="refresh_credentials"
    )
    rotated_at = models.DateTimeField(null=True)
    rotation_id = models.UUIDField(null=True)
    next_digest = models.CharField(max_length=64, blank=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=("session",),
                condition=Q(rotated_at__isnull=True),
                name="one_current_refresh_per_session",
            ),
            models.UniqueConstraint(
                fields=("session", "rotation_id"),
                name="unique_refresh_operation_per_session",
            ),
        ]


class LoginThrottle(models.Model):
    address = models.CharField(primary_key=True, max_length=64)
    window_start = models.DateTimeField(db_index=True)
    requests = models.PositiveSmallIntegerField()


class VerifiedEmail(models.Model):
    email = models.EmailField(unique=True)
    nickname = models.CharField(max_length=32, blank=True, default="")
    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    policy_version = models.CharField(max_length=100)
    consent_at = models.DateTimeField()
    email_login_only = models.BooleanField(default=False)


class RegistrationChallenge(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4, editable=False)
    email = models.EmailField(unique=True)
    nickname = models.CharField(max_length=32, blank=True, default="")
    password_hash = models.CharField(max_length=128)
    policy_version = models.CharField(max_length=100)
    consent_at = models.DateTimeField()
    digest = models.CharField(max_length=64)
    sent_at = models.DateTimeField(db_index=True)
    attempts = models.PositiveSmallIntegerField(default=0)


class EmailCodeSend(models.Model):
    recipient_digest = models.CharField(max_length=64)
    source_digest = models.CharField(max_length=64)
    purpose = models.CharField(max_length=24)
    sent_at = models.DateTimeField(db_index=True)

    class Meta:
        indexes = [
            models.Index(fields=["recipient_digest", "purpose", "sent_at"]),
            models.Index(fields=["source_digest", "sent_at"]),
        ]


class PasswordChangeChallenge(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4, editable=False)
    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    email = models.EmailField()
    digest = models.CharField(max_length=64)
    sent_at = models.DateTimeField(db_index=True)
    attempts = models.PositiveSmallIntegerField(default=0)
