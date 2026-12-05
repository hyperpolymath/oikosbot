#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
# SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell
# Guard: the composite action's default image must exist on the registry.
# v0.1.1 shipped a digest that was never pushed, so every caller died at
# `docker run` (exit 125) before producing SARIF. This asks the registry,
# anonymously, for the pinned manifest — the same way a caller's runner would.
# 0 = pinned image resolves, 1 = pinned image missing or unpinned,
# 2 = no check performed (network / registry unreachable).
set -Eeuo pipefail
trap 'echo "no check performed: registry probe failed" >&2; exit 2' ERR
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
for tool in curl jq; do
  command -v "$tool" >/dev/null || { echo "missing $tool" >&2; exit 2; }
done

# Read inputs.image.default whatever the indentation or YAML scalar style
# (single-quoted, double-quoted or plain, optionally with a trailing comment).
image=$(awk '
  { match($0, /^ */); ind = RLENGTH }
  !inimg && /^ *image: *$/ { inimg = 1; base = ind; next }
  inimg && !/^ *(#.*)?$/ && ind <= base { exit }
  inimg && /^ *default:/ {
    v = $0; sub(/^ *default: */, "", v)
    if (v ~ /^'\''/)      { sub(/^'\''/, "", v); sub(/'\'' *(#.*)?$/, "", v) }
    else if (v ~ /^"/)    { sub(/^"/, "", v);    sub(/" *(#.*)?$/, "", v) }
    else                  { sub(/ +#.*$/, "", v); sub(/ +$/, "", v) }
    print v; exit
  }' action.yml)
[[ -n $image ]] || { echo "could not read inputs.image.default from action.yml" >&2; exit 2; }

if [[ $image =~ ^ghcr\.io/([^@:]+)@(sha256:[0-9a-f]{64})$ ]]; then
  repo=${BASH_REMATCH[1]} ref=${BASH_REMATCH[2]}
else
  echo "FAIL: default image '$image' is not a ghcr.io digest pin" >&2
  exit 1
fi

token=$(curl -fsS "https://ghcr.io/token?scope=repository:${repo}:pull" | jq -r '.token // empty')
[[ -n $token ]] || { echo "no anonymous pull token for $repo (package private?)" >&2; exit 1; }

accept='application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json'
status=$(curl -sS -o /dev/null -w '%{http_code}' -I \
  -H "Authorization: Bearer $token" -H "Accept: $accept" \
  "https://ghcr.io/v2/${repo}/manifests/${ref}")

case $status in
  200) echo "ok: $image resolves anonymously"; exit 0 ;;
  404) echo "FAIL: $image does not exist on the registry (phantom pin)" >&2; exit 1 ;;
  *)   echo "no check performed: registry answered HTTP $status" >&2; exit 2 ;;
esac
