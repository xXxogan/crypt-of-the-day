from ipaddress import ip_network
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
AUTH_TRUSTED_PROXY_NETWORKS = tuple(
    ip_network(cidr.strip())
    for cidr in environ.get("CRYPT_TRUSTED_PROXY_CIDRS", "").split(",")
    if cidr.strip()
)
REGISTRATION_ENABLED = environ.get("CRYPT_REGISTRATION_ENABLED") == "1"
PRIVACY_POLICY_VERSION = environ.get("CRYPT_POLICY_VERSION", "").strip()
PRIVACY_POLICY_URL = environ.get("CRYPT_POLICY_URL", "").strip()
OTP_SIGNING_KEY = environ.get("CRYPT_OTP_SIGNING_KEY", "")
EMAIL_BACKEND = "django.core.mail.backends.smtp.EmailBackend"
EMAIL_HOST = environ.get("CRYPT_SMTP_HOST", "").strip()
EMAIL_USE_SSL = environ.get("CRYPT_SMTP_SSL") == "1"
try:
    EMAIL_PORT = int(environ.get("CRYPT_SMTP_PORT", "465" if EMAIL_USE_SSL else "587"))
except ValueError:
    EMAIL_PORT = 0
EMAIL_HOST_USER = environ.get("CRYPT_SMTP_USERNAME", "")
EMAIL_HOST_PASSWORD = environ.get("CRYPT_SMTP_PASSWORD", "")
EMAIL_USE_TLS = not EMAIL_USE_SSL and environ.get("CRYPT_SMTP_TLS", "1") != "0"
EMAIL_TIMEOUT = 3
DEFAULT_FROM_EMAIL = environ.get("CRYPT_SMTP_FROM", "").strip()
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
