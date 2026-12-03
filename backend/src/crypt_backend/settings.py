from os import environ
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parents[2]
SECRET_KEY = "local-development-only-crypt-of-the-day"
ALLOWED_HOSTS = ["localhost", "127.0.0.1", "[::1]"]
APPEND_SLASH = False
ROOT_URLCONF = "crypt_backend.urls"
INSTALLED_APPS = [
    "django.contrib.contenttypes",
    "django.contrib.auth",
    "crypt_backend",
    "crypt_backend.accounts",
]
MIDDLEWARE = ["django.middleware.common.CommonMiddleware"]
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"
TIME_ZONE = "UTC"
USE_TZ = True

AUTH_SIGNING_KEY = environ.get("CRYPT_AUTH_SIGNING_KEY", "")
AUTH_COOKIE_INSECURE = environ.get("CRYPT_AUTH_COOKIE_INSECURE") == "1"
DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.sqlite3",
        "NAME": environ.get("CRYPT_DB_PATH") or BASE_DIR / "db-game.sqlite3",
        "OPTIONS": {"transaction_mode": "IMMEDIATE"},
    },
}

WEB_ORIGINS = frozenset(
    origin.strip()
    for origin in environ.get(
        "CRYPT_WEB_ORIGINS", "http://localhost:8080,http://127.0.0.1:8080"
    ).split(",")
    if origin.strip()
)
