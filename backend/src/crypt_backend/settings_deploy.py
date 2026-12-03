import re
from os import environ
from pathlib import Path

from django.core.exceptions import ImproperlyConfigured

from .settings import *  # noqa: F403
from .settings import DATABASES as LOCAL_DATABASES


def _required(name, *, minimum_bytes=1, absolute_path=False):
    value = environ.get(name, "")
    if len(value.encode()) < minimum_bytes:
        raise ImproperlyConfigured(f"{name} must be configured for deployment.")
    if absolute_path and not Path(value).is_absolute():
        raise ImproperlyConfigured(f"{name} must be an absolute path.")
    return value


_host = _required("CRYPT_PUBLIC_HOST")
_label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
if len(_host) > 253 or not re.fullmatch(rf"{_label}(?:\.{_label})*", _host):
    raise ImproperlyConfigured("CRYPT_PUBLIC_HOST must be a DNS hostname.")

DEBUG = False
ALLOWED_HOSTS = [_host]
WEB_ORIGINS = frozenset({f"https://{_host}"})
SECRET_KEY = _required("CRYPT_DJANGO_SECRET_KEY", minimum_bytes=50)
AUTH_SIGNING_KEY = _required("CRYPT_AUTH_SIGNING_KEY", minimum_bytes=32)
AUTH_COOKIE_INSECURE = False
SECURE_PROXY_SSL_HEADER = (
    ("HTTP_X_FORWARDED_PROTO", "https")
    if environ.get("CRYPT_TRUST_PROXY_HTTPS") == "1"
    else None
)
DATABASES = {
    "default": {
        **LOCAL_DATABASES["default"],
        "NAME": _required("CRYPT_DB_PATH", absolute_path=True),
    }
}
_required("CRYPT_VERIFIER_EXECUTABLE", absolute_path=True)
