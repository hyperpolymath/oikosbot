#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
# SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell
# Guard: the composite action's default image must exist on the registry.
# v0.1.1 shipped a digest that was never pushed, so every caller died at
# `docker run` (exit 125) before producing SARIF. This asks the registry,
# anonymously, for the pinned manifest — the same way a caller's runner would.
# 0 = pinned image resolves anonymously
# 1 = pinned image missing, unpinned, or package not anonymously pullable
#     (private/deleted/never pushed — a caller would fail the same way)
# 2 = no check performed (network / registry unreachable / transient 5xx)
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
for tool in curl jq; do
  command -v "$tool" >/dev/null || { echo "missing $tool" >&2; exit 2; }
done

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

# Anonymous pull token. Capture HTTP status explicitly: curl -f would
# collapse a definitive 403 (package private/deleted/never pushed) into
# the same bucket as a network failure, hiding a broken pin as "no check".
token_body=$(mktemp); trap 'rm -f "$token_body"' EXIT
token_status=$(curl -sS --retry 2 --retry-delay 2 -o "$token_body" -w '%{http_code}' \
  "https://ghcr.io/token?scope=repository:${repo}:pull&service=ghcr.io") || {
  echo "no check performed: token endpoint unreachable" >&2; exit 2; }
case $token_status in
  200) ;;
  401|403)
    echo "FAIL: ghcr.io denied anonymous pull token for $repo (HTTP $token_status): package is private, deleted, or never pushed; callers cannot pull $image" >&2
    exit 1 ;;
  429|5*)
    echo "no check performed: token endpoint answered HTTP $token_status (transient)" >&2
    exit 2 ;;
  *)
    echo "no check performed: token endpoint answered HTTP $token_status" >&2
    exit 2 ;;
esac
token=$(jq -r '.token // empty' "$token_body")
[[ -n $token ]] || { echo "FAIL: no anonymous pull token for $repo (package private?)" >&2; exit 1; }

accept='application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json'
status=$(curl -sS --retry 2 --retry-delay 2 -o /dev/null -w '%{http_code}' -I \
  -H "Authorization: Bearer $token" -H "Accept: $accept" \
  "https://ghcr.io/v2/${repo}/manifests/${ref}") || {
  echo "no check performed: registry unreachable" >&2; exit 2; }

case $status in
  200) echo "ok: $image resolves anonymously"; exit 0 ;;
  401|403|404) echo "FAIL: $image does not resolve anonymously (HTTP $status; phantom pin or private package)" >&2; exit 1 ;;
  429|5*) echo "no check performed: registry answered HTTP $status (transient)" >&2; exit 2 ;;
  *) echo "no check performed: registry answered HTTP $status" >&2; exit 2 ;;
esac
