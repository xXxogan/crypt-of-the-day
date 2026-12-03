"""Exercise the published HTTP contract with the verifier in the API image."""

import json
import secrets
import subprocess
import sys
from http.cookies import SimpleCookie
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener
from uuid import uuid4

CREATE_FIXTURE = """
import json
import sys
from datetime import datetime, timezone

from django.contrib.auth import get_user_model

from crypt_backend.models import Day

seed, rules, password = json.load(sys.stdin)
date = datetime.now(timezone.utc).date()
Day.objects.create(date=date, seed=seed, rules=rules)
get_user_model().objects.create_user(username="smoke", password=password)
"""


def main():
    host, address, container = sys.argv[1:]
    fixture = json.load(sys.stdin)
    password = secrets.token_urlsafe(27)
    subprocess.run(
        [
            "docker",
            "exec",
            "-i",
            container,
            "python",
            "manage.py",
            "shell",
            "-c",
            CREATE_FIXTURE,
        ],
        input=json.dumps([fixture["seed"], fixture["rules"], password]),
        text=True,
        check=True,
        stdout=subprocess.DEVNULL,
    )

    opener = build_opener(ProxyHandler({}))

    def request(path, *, data=None, token=None, status=200):
        headers = {"Host": host, "Origin": f"https://{host}", "X-Crypt-Session": "1"}
        body = None
        if data is not None:
            headers["Content-Type"] = "application/json"
            body = json.dumps(data).encode()
        if token is not None:
            headers["Authorization"] = f"Bearer {token}"
        try:
            with opener.open(
                Request(f"http://{address}{path}", data=body, headers=headers),
                timeout=15,
            ) as response:
                if response.status != status:
                    raise RuntimeError(
                        f"{path}: expected HTTP {status}, got {response.status}"
                    )
                return json.load(response), response.headers
        except HTTPError as exc:
            raise RuntimeError(
                f"{path}: expected HTTP {status}, got {exc.code}"
            ) from None

    day, _ = request("/api/day")
    assert (day["seed"], day["rules"]) == (fixture["seed"], fixture["rules"])
    login, headers = request(
        "/api/auth/login", data={"username": "smoke", "password": password}
    )
    cookie = SimpleCookie(headers["Set-Cookie"])["crypt_refresh"]
    assert cookie["secure"] and cookie["httponly"] and cookie["path"] == "/api/auth"
    token = login["access_token"]

    attempt, _ = request(
        "/api/attempts",
        data={"date": day["date"], "start_key": str(uuid4())},
        token=token,
        status=201,
    )
    result, _ = request(
        "/api/runs",
        data={"attempt_id": attempt["attempt"]["id"], "record": fixture["record"]},
        token=token,
        status=201,
    )
    for field in ("score", "depth", "kills", "status", "state_hash"):
        assert result[field] == fixture[field], f"Unexpected verified {field}"
    assert result["date"] == day["date"]

    replay, _ = request(f"/api/runs/{result['id']}/replay", token=token)
    assert replay == {
        "run": result,
        "seed": fixture["seed"],
        "rules": fixture["rules"],
        "record": fixture["record"],
    }
    print(f"Verified score {result['score']} and replay hash {result['state_hash']}")


if __name__ == "__main__":
    main()
