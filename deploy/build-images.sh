#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  printf 'Usage: %s <image-tag> <https-origin>\n' "${0##*/}" >&2
  exit 2
fi

tag=$1
origin=$2
if [[ ! $tag =~ ^[[:alnum:]_][[:alnum:]_.-]{0,127}$ ]]; then
  printf 'Invalid image tag: %s\n' "$tag" >&2
  exit 2
fi
if [[ ! $origin =~ ^https://[a-zA-Z0-9.-]+(:[0-9]{1,5})?$ ]]; then
  printf 'Expected an HTTPS origin without a path: %s\n' "$origin" >&2
  exit 2
fi

root_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
stage_dir=$(mktemp -d)
trap 'rm -rf -- "$stage_dir"' EXIT

mkdir -p "$stage_dir/api/backend" "$stage_dir/web"
cp "$root_dir/backend/manage.py" "$root_dir/backend/pyproject.toml" "$root_dir/backend/uv.lock" \
  "$stage_dir/api/backend/"
cp -R "$root_dir/backend/src" "$stage_dir/api/backend/"
find "$stage_dir/api/backend/src" -type f -name '*.pyc' -delete
cp "$root_dir/deploy/web/default.conf" "$stage_dir/web/"

(
  cd "$root_dir/app"
  flutter pub get --enforce-lockfile
  flutter gen-l10n
  dart run build_runner build
  flutter build web --release --no-pub --no-web-resources-cdn \
    --dart-define="CRYPT_API_URL=$origin" --output="$stage_dir/web/site"
)

(
  cd "$root_dir"
  dart compile exe --target-os=linux --target-arch=x64 \
    --output="$stage_dir/api/verify" verifier/bin/verify.dart
)

for image in api web; do
  docker buildx build --platform linux/amd64 --load \
    --file "$root_dir/deploy/$image/Dockerfile" \
    --tag "crypt-of-the-day-$image:$tag" "$stage_dir/$image"
done
