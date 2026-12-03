#!/usr/bin/env bash
set -euo pipefail

repo=xXxogan/crypt-of-the-day
namespace=crypt-of-the-day
api=crypt-of-the-day-api
web=crypt-of-the-day-web
origin=https://crypt-of-the-day.duckdns.org
state=${STATE_DIRECTORY:-/var/lib/crypt-of-the-day-deploy}
archive=crypt-linux-amd64.tar.gz
max_asset_size=536870912

exec 9>"$state/lock"
flock -n 9 || exit 0

main_sha() {
  GIT_TERMINAL_PROMPT=0 timeout 20s git ls-remote "https://github.com/$repo.git" refs/heads/main |
    cut -f 1
}

kube() {
  k3s kubectl --namespace "$namespace" "$@"
}

get_image() {
  kube get "deployment/$1" -o 'jsonpath={.spec.template.spec.containers[0].image}'
}

sha=$(main_sha) || exit 1
[[ -n $sha ]] || exit 0
[[ $sha =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]
if [[ -f $state/rejected-sha ]] && [[ $(<"$state/rejected-sha") == "$sha" ]]; then
  exit 0
fi
old_api=$(get_image "$api")
old_web=$(get_image "$web")
new_api="$api:$sha"
new_web="$web:$sha"
if [[ $old_api == "$new_api" && $old_web == "$new_web" ]]; then
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
tag=deploy-$sha
status=$(curl -sS --proto '=https' --max-time 25 -o "$work/release.json" -w '%{http_code}' \
  "https://api.github.com/repos/$repo/releases/tags/$tag")
if [[ $status == 404 ]]; then
  exit 0
fi
[[ $status == 200 ]]

url="https://github.com/$repo/releases/download/$tag/$archive"
digest=$(python3 - "$work/release.json" "$tag" "$archive" "$url" "$max_asset_size" <<'PY'
import json
import re
import sys

path, tag, artifact, url, max_size = sys.argv[1:]
with open(path) as stream:
    release = json.load(stream)
if release["tag_name"] != tag or release["draft"]:
    raise SystemExit("Unexpected GitHub release")
asset, = (item for item in release["assets"] if item["name"] == artifact)
if asset["state"] != "uploaded" or asset["browser_download_url"] != url:
    raise SystemExit("Unexpected release asset URL or upload state")
if not 0 < asset["size"] <= int(max_size):
    raise SystemExit("Unexpected release asset size")
digest = asset["digest"]
if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest or ""):
    raise SystemExit("Missing or invalid release asset digest")
print(digest.split(":")[1])
PY
)

curl -fsSL --proto '=https' --proto-redir '=https' --max-time 180 \
  --max-filesize "$max_asset_size" "$url" -o "$work/$archive"
printf '%s  %s\n' "$digest" "$work/$archive" | sha256sum --check
python3 - "$work/$archive" "$new_api" "$new_web" <<'PY'
import json
import sys
import tarfile

path, api, web = sys.argv[1:]
with tarfile.open(path, "r:gz") as archive:
    manifest = json.load(archive.extractfile("manifest.json"))
tags = sorted(tag for image in manifest for tag in image["RepoTags"])
if len(manifest) != 2 or tags != sorted([api, web]):
    raise SystemExit("Archive must contain exactly the two expected game images")
PY

if [[ $(main_sha) != "$sha" ]]; then
  echo "main changed during download"
  exit 0
fi
gzip -dc "$work/$archive" | k3s ctr images import --platform linux/amd64 -
for image in "$new_api" "$new_web"; do
  k3s crictl inspecti "$image" >/dev/null
done

rollout() {
  local deploy=$1 image=$2
  kube set image "deployment/$deploy" "${deploy##*-}=$image" &&
    kube rollout status "deployment/$deploy" --timeout=100s
}
public_health() {
  # Ingress may still route to the previous endpoint when rollout status first succeeds.
  local options=(-fsS --max-time 10 --retry 8 --retry-delay 2 --retry-max-time 30 --retry-connrefused)
  curl "${options[@]}" "$origin/" -o "$work/index.html" &&
    grep -Fq 'flutter_bootstrap.js' "$work/index.html" &&
    curl "${options[@]}" "$origin/api/day" -o "$work/day.json" &&
    python3 -c 'import json,sys; assert isinstance(json.load(sys.stdin)["seed"], int)' < "$work/day.json"
}

if rollout "$api" "$new_api" && rollout "$web" "$new_web" && public_health; then
  rm -f -- "$state/rejected-sha"
  echo "Deployed $sha"
else
  printf '%s\n' "$sha" > "$state/rejected-sha"
  echo "Deployment failed, restoring previous images" >&2
  rollout "$api" "$old_api" || echo "API rollback did not become ready" >&2
  rollout "$web" "$old_web" || echo "Web rollback did not become ready" >&2
  public_health || echo "Public health check failed after rollback" >&2
  exit 1
fi
