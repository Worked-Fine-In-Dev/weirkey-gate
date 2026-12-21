#!/usr/bin/env bash
# The gate's uv runs next to the Weirkey token, so action.yml must pin a fixed uv whose checksum
# ships with the pinned setup-uv commit, and make setup-uv refuse any other. setup-uv must work in
# the action's directory, not the caller's checkout (where `uv python find` would run a committed
# .venv/bin/python), and gate.sh must call setup-uv's uv by path, never `uv` from PATH.
set -euo pipefail
action="${1:-action.yml}"

# The setup-uv step: from its `uses:` line up to the next step.
step=$(awk '/^ *- uses: astral-sh\/setup-uv@/ {on = 1; print; next} on && /^ *- / {exit} on' "$action")
sha=$(sed -nE 's/.*astral-sh\/setup-uv@([0-9a-f]{40})([[:space:]].*)?$/\1/p' <<<"$step")
version=$(sed -nE 's/^ *version: "([0-9]+\.[0-9]+\.[0-9]+)"([[:space:]].*)?$/\1/p' <<<"$step")
fail() { echo "::error file=$action::$1"; exit 1; }
[[ -n "$sha" ]] || fail "setup-uv must be pinned to a full commit SHA"
[[ -n "$version" ]] || fail "setup-uv must install a fixed uv version, e.g. version: \"0.13.12\""
grep -qE '^ *require-checksums: "true"([[:space:]].*)?$' <<<"$step" || fail 'setup-uv needs require-checksums: "true"'
! grep -qE '^ *(version-file|checksum):' <<<"$step" || fail "setup-uv must not take version-file or checksum"
grep -qE '^ *working-directory: \$\{\{ github\.action_path \}\}([[:space:]].*)?$' <<<"$step" ||
  fail "setup-uv needs working-directory: \${{ github.action_path }}"
id=$(sed -nE 's/^ *id: ([A-Za-z0-9_-]+)([[:space:]].*)?$/\1/p' <<<"$step")
[[ -n "$id" ]] || fail "setup-uv needs an id, to pass its uv-path to gate.sh"
grep -qE "^ *WEIRKEY_UV: \\\$\\{\\{ steps\\.$id\\.outputs\\.uv-path \\}\\}([[:space:]].*)?\$" "$action" ||
  fail "the gate step needs WEIRKEY_UV: \${{ steps.$id.outputs.uv-path }}"
gate="$(dirname "$action")/gate.sh"
! grep -nE '(^|[;&|(]|then|do)[[:space:]]*uv([[:space:]]|$)' "$gate" ||
  fail "gate.sh must run \"\$uv\" (WEIRKEY_UV), not uv from PATH"

known=$(curl -sSf --retry 3 \
  "https://raw.githubusercontent.com/astral-sh/setup-uv/$sha/src/download/checksum/known-checksums.json")
for platform in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-pc-windows-msvc \
  aarch64-pc-windows-msvc x86_64-apple-darwin aarch64-apple-darwin; do
  jq -e --arg k "$platform-$version" 'has($k)' <<<"$known" >/dev/null ||
    fail "setup-uv $sha bundles no checksum for uv $version on $platform; pin a uv it bundles"
done
echo "uv $version: checksums bundled with setup-uv $sha, require-checksums on, run from the action's directory"
