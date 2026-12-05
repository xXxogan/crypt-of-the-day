#!/usr/bin/env bash
set -euo pipefail

tag=${1:?Usage: smoke-images.sh IMAGE_TAG}
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
temp_dir=$(mktemp -d)
api_container=
web_container=
cleanup() {
  if [[ -n $api_container ]]; then docker rm -f "$api_container" >/dev/null || true; fi
  if [[ -n $web_container ]]; then docker rm -f "$web_container" >/dev/null || true; fi
  rm -rf -- "$temp_dir"
}
trap cleanup EXIT

host=crypt-of-the-day.duckdns.org
umask 077
{
  printf 'CRYPT_PUBLIC_HOST=%s\n' "$host"
  printf 'CRYPT_DJANGO_SECRET_KEY=%s\n' "$(openssl rand -hex 40)"
  printf 'CRYPT_AUTH_SIGNING_KEY=%s\n' "$(openssl rand -hex 32)"
} > "$temp_dir/api.env"

api_container=$(docker run -d --platform linux/amd64 --env-file "$temp_dir/api.env" \
  -p 127.0.0.1::8000 "crypt-of-the-day-api:$tag")
web_container=$(docker run -d --platform linux/amd64 \
  -p 127.0.0.1::8080 "crypt-of-the-day-web:$tag")
api=$(docker port "$api_container" 8000/tcp)
web=$(docker port "$web_container" 8080/tcp)

if ! curl -fsS --retry 20 --retry-all-errors --retry-delay 1 --max-time 3 \
    -H "Host: $host" "http://$api/healthz" >/dev/null ||
  ! curl -fsS --retry 20 --retry-all-errors --retry-delay 1 --max-time 3 \
    "http://$web/" > "$temp_dir/index.html"; then
  docker logs "$api_container"
  docker logs "$web_container"
  exit 1
fi

grep -Fq 'flutter_bootstrap.js' "$temp_dir/index.html"
grep -Fq 'legal/cookie-notice.js' "$temp_dir/index.html"
for page in privacy cookies consent; do
  curl -fsS "http://$web/legal/$page.html" > "$temp_dir/$page.html"
  grep -Fq 'crypt-of-the-day@mail.ru' "$temp_dir/$page.html"
done
test "$(curl -sS -o /dev/null -w '%{http_code}' "http://$web/assets/smoke-missing.js")" = 404
dart "$script_dir/smoke-fixture.dart" | python3 "$script_dir/smoke-api.py" "$host" "$api" "$api_container"
