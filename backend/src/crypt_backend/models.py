from uuid import uuid4

from django.conf import settings
from django.db import models


class Day(models.Model):
    CURRENT_RULES = 3

    date = models.DateField(primary_key=True)
    seed = models.PositiveBigIntegerField()
    rules = models.PositiveSmallIntegerField(default=CURRENT_RULES)


class Attempt(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid4, editable=False)
    account = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    day = models.ForeignKey(Day, on_delete=models.CASCADE)
    start_key = models.UUIDField()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=("account", "day"), name="unique_daily_attempt"
            ),
        ]


class Run(models.Model):
    day = models.ForeignKey(Day, on_delete=models.CASCADE)
    attempt = models.OneToOneField(
        Attempt, on_delete=models.CASCADE, null=True, related_name="result"
    )
    record = models.TextField()
    record_digest = models.CharField(max_length=64)
    score = models.PositiveIntegerField()
    depth = models.PositiveSmallIntegerField()
    kills = models.PositiveIntegerField()
    status = models.CharField(max_length=7)
    state_hash = models.CharField(max_length=8)
    death_x = models.PositiveSmallIntegerField(null=True)
    death_y = models.PositiveSmallIntegerField(null=True)

    class Meta:
        indexes = [models.Index(fields=("day", "-score", "id"), name="daily_run_rank")]
        constraints = [
            models.CheckConstraint(
                condition=(
                    models.Q(death_x__isnull=True, death_y__isnull=True)
                    | models.Q(
                        status="dead",
                        death_x__isnull=False,
                        death_y__isnull=False,
                        death_x__lte=79,
                        death_y__lte=39,
                    )
                ),
                name="run_death_position_valid",
            )
        ]


class Grave(models.Model):
    run = models.OneToOneField(Run, on_delete=models.CASCADE, related_name="grave")
    message = models.CharField(max_length=140)
