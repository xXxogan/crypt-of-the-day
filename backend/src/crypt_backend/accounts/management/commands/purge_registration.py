from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone

from ...registration import purge_expired


class Command(BaseCommand):
    help = (
        "Remove expired registration challenges and expired email rate-limit records."
    )

    @transaction.atomic
    def handle(self, *args, **options):
        purge_expired(timezone.now())
