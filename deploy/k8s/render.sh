#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
  printf 'Usage: %s <release-tag>\n' "$0" >&2
  exit 2
fi

tag=$1
LC_ALL=C
export LC_ALL
case "$tag" in
  ''|latest|unconfigured|[!A-Za-z0-9_]*|*[!A-Za-z0-9_.-]*)
    printf 'Use an explicit image release tag.\n' >&2
    exit 2
    ;;
esac
if [ "${#tag}" -gt 128 ]; then
  printf 'Use an explicit image release tag.\n' >&2
  exit 2
fi

base_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
stage=$(mktemp -d "${TMPDIR:-/tmp}/crypt-k8s.XXXXXX")
trap 'rm -rf -- "$stage"' 0

mkdir "$stage/base"
cp "$base_dir"/api.yaml "$base_dir"/ingress.yaml "$base_dir"/kustomization.yaml \
  "$base_dir"/namespace.yaml "$base_dir"/web.yaml "$stage/base"

cat > "$stage/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - base
images:
  - name: crypt-of-the-day-api
    newTag: "$tag"
  - name: crypt-of-the-day-web
    newTag: "$tag"
EOF

kubectl kustomize "$stage"
