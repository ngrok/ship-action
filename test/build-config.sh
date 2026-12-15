#!/usr/bin/env bash
# Run the action's config step with a local stand-in for the two HTTP responses.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

export NGROK_APP_ID=app_test NGROK_API_URL=https://ship.invalid
export ACTIONS_ID_TOKEN_REQUEST_URL='https://oidc.invalid/token?job=42'
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=test-token
export NGROK_ACTION_VERSION NGROK_COMMIT_SHA GITHUB_OUTPUT
NGROK_ACTION_VERSION=$(cat VERSION)
NGROK_COMMIT_SHA=$(git rev-parse HEAD)
GITHUB_OUTPUT=$(mktemp)
trap 'rm -f "$GITHUB_OUTPUT"' EXIT

curl() {
	local body_file=
	while (($#)); do
		case "$1" in
		"$ACTIONS_ID_TOKEN_REQUEST_URL"*)
			echo '{"value":"test-oidc"}'
			return
			;;
		-o)
			body_file=$2
			shift
			;;
		"$NGROK_API_URL/v1/github-actions/build-config")
			printf '%s' "$CONFIG_BODY" >"$body_file"
			echo "$CONFIG_STATUS"
			return
			;;
		esac
		shift
	done
	return 1
}
export -f curl

fetch() {
	: >"$GITHUB_OUTPUT"
	CONFIG_STATUS=$1 CONFIG_BODY=$2 scripts/fetch-build-config.sh
}

output() {
	awk -F '<<' -v key="$1" '$1 == key { getline; print; exit }' "$GITHUB_OUTPUT"
}

fetch 204 ''
test ! -s "$GITHUB_OUTPUT"

if fetch 404 '{"error":"app not found"}' >/dev/null; then
	echo "expected a rejected config request to fail" >&2
	exit 1
fi

config='{"image_reference":"ghcr.io/example/web","build":{"provider":"dockerfile"}}'
fetch 200 "$config"
test "$(output image)" = "ghcr.io/example/web:${NGROK_COMMIT_SHA}"

tag="${NGROK_COMMIT_SHA}-42-2"
fetch 200 "$(jq -c --arg tag "$tag" '.image_tag = $tag' <<<"$config")"
test "$(output image)" = "ghcr.io/example/web:${tag}"
test "$(output sha)" = "$NGROK_COMMIT_SHA"
