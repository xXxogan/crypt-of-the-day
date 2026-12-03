import json
import os
import re
import subprocess
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
RESULT_FIELDS = {"score", "depth", "kills", "status", "state_hash"}
POSITION_FIELD = "death_position"
MAX_RESULT_INTEGER = 2_147_483_647


class InvalidRecord(Exception):
    pass


class VerificationUnavailable(Exception):
    pass


def verify_run(seed, rules, record):
    executable = os.environ.get("CRYPT_VERIFIER_EXECUTABLE")
    if executable:
        if not Path(executable).is_absolute():
            raise VerificationUnavailable(
                "The verifier executable path must be absolute."
            )
        command = [executable, "--death-position"]
    else:
        command = [
            os.environ.get("CRYPT_DART", "dart"),
            "run",
            "verifier/bin/verify.dart",
            "--death-position",
        ]

    try:
        process = subprocess.run(
            command,
            input=json.dumps({"seed": seed, "rules": rules, "record": record}),
            capture_output=True,
            encoding="utf-8",
            timeout=8,
            cwd=REPO_ROOT,
            shell=False,
        )
    except (OSError, subprocess.TimeoutExpired, UnicodeError) as error:
        raise VerificationUnavailable("The verifier could not complete.") from error

    if process.returncode == 2:
        raise InvalidRecord
    if process.returncode != 0:
        raise VerificationUnavailable(
            f"The verifier exited with code {process.returncode}."
        )

    try:
        result = json.loads(process.stdout)
    except (ValueError, RecursionError) as error:
        raise VerificationUnavailable("The verifier returned invalid JSON.") from error
    if not _is_result(result):
        raise VerificationUnavailable("The verifier returned an invalid result.")
    return result


def _is_result(result):
    return (
        isinstance(result, dict)
        and (result.keys() - {POSITION_FIELD}) == RESULT_FIELDS
        and _is_integer(result["score"], 0, MAX_RESULT_INTEGER)
        and _is_integer(result["depth"], 1, 2)
        and _is_integer(result["kills"], 0, MAX_RESULT_INTEGER)
        and result["status"] in ("dead", "escaped")
        and isinstance(result["state_hash"], str)
        and re.fullmatch(r"[0-9A-F]{8}", result["state_hash"]) is not None
        and (
            POSITION_FIELD not in result
            or result["status"] == "dead"
            and _is_position(result[POSITION_FIELD])
        )
    )


def _is_position(position):
    return (
        isinstance(position, dict)
        and position.keys() == {"x", "y"}
        and _is_integer(position["x"], 0, 79)
        and _is_integer(position["y"], 0, 39)
    )


def _is_integer(value, minimum, maximum):
    return type(value) is int and minimum <= value <= maximum
