import json
import re
from datetime import UTC, date, datetime
from hashlib import sha256
from secrets import randbits
from sqlite3 import SQLITE_BUSY, SQLITE_LOCKED
from uuid import UUID

from django.db import DatabaseError, OperationalError
from django.http import JsonResponse, UnreadablePostError
from django.views.decorators.cache import never_cache
from django.views.decorators.http import require_GET

from .accounts.sessions import authenticate_request
from .cors import local_cors
from .models import Attempt, Day, Grave, Run
from .verifier import InvalidRecord, VerificationUnavailable, verify_run

MAX_BODY_BYTES = 16_384
MAX_RECORD_LENGTH = 10_011
GRAVE_REACTIONS = ("🕯️", "⚔️", "💀", "🔥", "🛡️", "👀")
RECORD_PREFIX = f"{Day.CURRENT_RULES}:"
NETWORK_RECORD = re.compile(rf"{RECORD_PREFIX}([0-9a-fA-F]{{8}}):([0-9a]*)")


@require_GET
@never_cache
def health(request):
    try:
        Day.objects.exists()
    except DatabaseError:
        return _error("database_unavailable", 503)
    return JsonResponse({"status": "ok"})


@local_cors("GET")
@never_cache
def daily_challenge(request):
    day = _issue_day(utc_today())
    if day.rules != Day.CURRENT_RULES:
        return _error("day_unavailable", 409)
    return JsonResponse(
        {"date": day.date.isoformat(), "seed": day.seed, "rules": day.rules}
    )


@local_cors(("GET", "POST"), authorized=True)
@never_cache
def attempts(request):
    account = authenticate_request(request)
    if account is None:
        return _error("authentication_required", 401)

    if request.method == "GET":
        try:
            requested_day = _iso_date(request.GET.get("date"))
        except ValueError:
            return _error("bad_payload", 400)
        attempt = _attempts_for(account).filter(day_id=requested_day).first()
        return JsonResponse({"attempt": _attempt_json(attempt) if attempt else None})

    try:
        payload = _read_payload(request, {"date", "start_key"})
        requested_day = _iso_date(payload["date"])
        start_key = _uuid(payload["start_key"], version=4)
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)

    today = utc_today()
    if requested_day != today:
        attempt = (
            _attempts_for(account)
            .filter(day_id=requested_day, start_key=start_key, result__isnull=True)
            .first()
            if requested_day < today
            else None
        )
        if attempt is None:
            return _error("day_changed", 409)
        return JsonResponse({"attempt": _attempt_json(attempt), "can_initialize": True})

    try:
        day = _issue_day(today)
        if day.rules != Day.CURRENT_RULES:
            return _error("day_unavailable", 409)
        attempt, created = _attempts_for(account).get_or_create(
            day=day, defaults={"account": account, "start_key": start_key}
        )
    except OperationalError as error:
        if _sqlite_is_busy(error):
            return _error("temporarily_unavailable", 503)
        raise

    attempt_data = _attempt_json(attempt)
    return JsonResponse(
        {
            "attempt": attempt_data,
            "can_initialize": attempt.start_key == start_key
            and attempt_data["status"] == "open",
        },
        status=201 if created else 200,
    )


@local_cors("GET", authorized=True)
@never_cache
def history(request):
    account = authenticate_request(request)
    if account is None:
        return _error("authentication_required", 401)

    months = request.GET.getlist("month")
    if set(request.GET) != {"month"} or len(months) != 1:
        return _error("bad_month", 400)
    month = months[0]
    try:
        start = _iso_date(f"{month}-01")
    except ValueError:
        return _error("bad_month", 400)

    today = utc_today()
    account_since = account.date_joined.astimezone(UTC).date()
    current_month = today.replace(day=1)
    if not account_since.replace(day=1) <= start <= current_month:
        return _error("bad_month", 400)

    attempts = _attempts_for(account).filter(day_id__gte=max(start, account_since))
    if start == current_month:
        attempts = attempts.filter(day_id__lte=today)
    else:
        following_month = date(start.year + start.month // 12, start.month % 12 + 1, 1)
        attempts = attempts.filter(day_id__lt=following_month)
    days = []
    for attempt in attempts.defer("result__record").order_by("day_id"):
        result = getattr(attempt, "result", None)
        days.append(
            {
                "date": attempt.day_id.isoformat(),
                "status": "verified" if result is not None else "open",
                "result": _run_json(result) if result is not None else None,
            }
        )
    return JsonResponse(
        {
            "month": month,
            "today": today.isoformat(),
            "account_since": account_since.isoformat(),
            "days": days,
        }
    )


@local_cors("POST", authorized=True)
@never_cache
def submit_run(request):
    account = authenticate_request(request)
    if account is None:
        return _error("authentication_required", 401)

    try:
        payload = _read_payload(request, {"attempt_id", "record"})
        attempt_id = _uuid(payload["attempt_id"])
        record = payload["record"]
        if not isinstance(record, str) or len(record) > MAX_RECORD_LENGTH:
            raise ValueError("Expected a bounded record string.")
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)

    attempt = _attempts_for(account).filter(pk=attempt_id).first()
    if attempt is None:
        return _error("unknown_attempt", 404)

    match = NETWORK_RECORD.fullmatch(record)
    if match is None:
        return _error("invalid_record", 422)
    seed, actions = match.groups()
    day = attempt.day
    canonical = f"{RECORD_PREFIX}{seed.lower()}:{actions}"
    digest = sha256(canonical.encode("ascii")).hexdigest()

    existing = getattr(attempt, "result", None)
    if existing is not None:
        return _repeat_result(existing, digest)

    if int(seed, 16) != day.seed:
        return _error("invalid_record", 422)
    try:
        result = verify_run(day.seed, day.rules, canonical).copy()
    except InvalidRecord:
        return _error("invalid_record", 422)
    except VerificationUnavailable:
        return _error("verification_unavailable", 503)

    death_position = result.pop("death_position", {})
    try:
        run, created = Run.objects.get_or_create(
            attempt=attempt,
            defaults={
                "day": day,
                "record": canonical,
                "record_digest": digest,
                "death_x": death_position.get("x"),
                "death_y": death_position.get("y"),
                **result,
            },
        )
    except OperationalError as error:
        if _sqlite_is_busy(error):
            return _error("temporarily_unavailable", 503)
        raise
    if not created:
        return _repeat_result(run, digest)
    return JsonResponse(_run_json(run), status=201)


@local_cors(("GET", "POST"), authorized=True)
@never_cache
def run_grave(request, run_id):
    account = authenticate_request(request)
    if account is None:
        return _error("authentication_required", 401)

    run = Run.objects.filter(
        pk=run_id, attempt__account=account, day__rules=Day.CURRENT_RULES
    ).first()
    if run is None:
        return _error("unknown_run", 404)

    eligible = (
        run.status == "dead" and run.death_x is not None and run.death_y is not None
    )
    if request.method == "GET":
        grave = getattr(run, "grave", None)
        if grave is not None and grave.message not in GRAVE_REACTIONS:
            grave = None
        return JsonResponse(
            {
                "can_publish": eligible and grave is None,
                "grave": _grave_json(grave) if grave else None,
            }
        )
    if not eligible:
        return _error("grave_unavailable", 409)

    try:
        body = _read_payload(request, {"message"})
    except ValueError, RecursionError, UnreadablePostError:
        return _error("bad_payload", 400)
    message = body["message"]
    if not isinstance(message, str):
        return _error("bad_payload", 400)
    if message not in GRAVE_REACTIONS:
        return _error("invalid_message", 422)

    try:
        grave, published = Grave.objects.get_or_create(
            run=run, defaults={"message": message}
        )
        if grave.message not in GRAVE_REACTIONS:
            updated = (
                Grave.objects.filter(pk=grave.pk)
                .exclude(message__in=GRAVE_REACTIONS)
                .update(message=message)
            )
            if updated:
                grave.message = message
                published = True
            else:
                grave.refresh_from_db(fields=["message"])
    except OperationalError as error:
        if _sqlite_is_busy(error):
            return _error("temporarily_unavailable", 503)
        raise
    if grave.message != message:
        return _error("grave_already_published", 409)
    return JsonResponse(_grave_json(grave), status=201 if published else 200)


@local_cors("GET", authorized=True)
@never_cache
def floor_graves(request):
    if authenticate_request(request) is None:
        return _error("authentication_required", 401)
    if set(request.GET) != {"date", "floor"} or any(
        len(request.GET.getlist(field)) != 1 for field in ("date", "floor")
    ):
        return _error("bad_payload", 400)
    try:
        run_date = _iso_date(request.GET["date"])
    except ValueError:
        return _error("bad_payload", 400)
    floor_text = request.GET["floor"]
    if floor_text not in {"1", "2"}:
        return _error("bad_payload", 400)
    floor = int(floor_text)
    if not Day.objects.filter(date=run_date, rules=Day.CURRENT_RULES).exists():
        return _error("unknown_day", 404)

    graves = (
        Grave.objects.filter(
            run__day_id=run_date, run__depth=floor, message__in=GRAVE_REACTIONS
        )
        .select_related("run")
        .order_by("-id")[:100]
    )
    return JsonResponse(
        {
            "date": run_date.isoformat(),
            "floor": floor,
            "graves": [_grave_json(grave) for grave in graves],
        }
    )


@local_cors("GET", authorized=True)
@never_cache
def run_replay(request, run_id):
    account = authenticate_request(request)
    if account is None:
        return _error("authentication_required", 401)

    run = (
        Run.objects.select_related("day", "attempt")
        .filter(pk=run_id, day__rules=Day.CURRENT_RULES)
        .first()
    )
    if run is None:
        return _error("unknown_run", 404)

    is_owner = run.attempt_id is not None and run.attempt.account_id == account.pk
    if not is_owner and run.day_id >= utc_today():
        return _error("replay_locked", 409)

    match = (
        NETWORK_RECORD.fullmatch(run.record)
        if len(run.record) <= MAX_RECORD_LENGTH
        else None
    )
    if match is None or int(match[1], 16) != run.day.seed or not match[2]:
        return _error("replay_unavailable", 409)

    return JsonResponse(
        {
            "run": _run_json(run),
            "seed": run.day.seed,
            "rules": run.day.rules,
            "record": run.record,
        }
    )


@local_cors("GET")
@never_cache
def leaderboard(request):
    requested_date = request.GET.get("date")
    try:
        run_date = utc_today() if requested_date is None else _iso_date(requested_date)
    except ValueError:
        return _error("bad_payload", 400)

    ranked = Run.objects.filter(day_id=run_date, day__rules=Day.CURRENT_RULES).order_by(
        "-score", "id"
    )[:10]
    return JsonResponse(
        {"date": run_date.isoformat(), "runs": [_run_json(run) for run in ranked]}
    )


def utc_today():
    return datetime.now(UTC).date()


def _issue_day(day):
    return Day.objects.get_or_create(date=day, defaults={"seed": lambda: randbits(32)})[
        0
    ]


def _attempts_for(account):
    return Attempt.objects.filter(
        account=account, day__rules=Day.CURRENT_RULES
    ).select_related("day", "result")


def _attempt_json(attempt):
    result = getattr(attempt, "result", None)
    return {
        "id": str(attempt.pk),
        "date": attempt.day_id.isoformat(),
        "seed": attempt.day.seed,
        "rules": attempt.day.rules,
        "status": "verified" if result is not None else "open",
        "result": _run_json(result) if result is not None else None,
    }


def _repeat_result(run, digest):
    if run.record_digest != digest:
        return _error("attempt_already_verified", 409)
    return JsonResponse(_run_json(run))


def _sqlite_is_busy(error):
    code = getattr(error.__cause__, "sqlite_errorcode", 0)
    return (code & 0xFF) in {SQLITE_BUSY, SQLITE_LOCKED}


def _read_payload(request, fields):
    if request.content_type.lower() != "application/json":
        raise ValueError("Expected application/json.")
    body = request.read(MAX_BODY_BYTES + 1)
    if len(body) > MAX_BODY_BYTES:
        raise ValueError("Request body is too large.")
    payload = json.loads(body.decode("utf-8"), object_pairs_hook=_unique_keys)
    if not isinstance(payload, dict) or payload.keys() != fields:
        raise ValueError("Unexpected request fields.")
    return payload


def _unique_keys(pairs):
    result = dict(pairs)
    if len(pairs) != len(result):
        raise ValueError("JSON fields must be unique.")
    return result


def _iso_date(value):
    if not isinstance(value, str) or len(value) != 10:
        raise ValueError("Expected YYYY-MM-DD.")
    parsed = date.fromisoformat(value)
    if parsed.isoformat() != value:
        raise ValueError("Expected YYYY-MM-DD.")
    return parsed


def _uuid(value, *, version=None):
    if not isinstance(value, str) or len(value) != 36:
        raise ValueError("Expected a canonical UUID.")
    parsed = UUID(value)
    if str(parsed) != value.lower() or (
        version is not None and parsed.version != version
    ):
        raise ValueError("Expected a canonical UUID.")
    return parsed


def _error(code, status):
    response = JsonResponse({"error": code}, status=status)
    if status == 401:
        response["WWW-Authenticate"] = "Bearer"
    return response


def _run_json(run):
    return {
        "id": run.pk,
        "date": run.day_id.isoformat(),
        "score": run.score,
        "depth": run.depth,
        "kills": run.kills,
        "status": run.status,
        "state_hash": run.state_hash,
    }


def _grave_json(grave):
    run = grave.run
    return {
        "id": grave.pk,
        "date": run.day_id.isoformat(),
        "floor": run.depth,
        "x": run.death_x,
        "y": run.death_y,
        "message": grave.message,
    }
