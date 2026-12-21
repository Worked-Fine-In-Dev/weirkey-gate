#!/usr/bin/env bash
# gate.sh must refuse an api-url that would send the token unencrypted before it runs anything,
# and pass a safe one on to the install. The uv setup-uv installed (WEIRKEY_UV) is a stub that
# records that it was called; a `uv` on PATH must never run.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/setup-uv"
printf '#!/usr/bin/env bash\ntouch "%s/uv-called"\nexit 1\n' "$tmp" >"$tmp/setup-uv/uv"
printf '#!/usr/bin/env bash\ntouch "%s/path-uv-called"\nexit 1\n' "$tmp" >"$tmp/bin/uv"
chmod +x "$tmp/setup-uv/uv" "$tmp/bin/uv"

run() {
  rm -f "$tmp/uv-called"
  PATH="$tmp/bin:$PATH" WEIRKEY_UV="$tmp/setup-uv/uv" WEIRKEY_API_URL="$1" WEIRKEY_TOKEN=t INPUT_REQUEST=r INPUT_SYSTEM=s \
    INPUT_ACTION=a INPUT_RESOURCES=x INPUT_PARAMS='' INPUT_DURATION=60 INPUT_JUSTIFICATION='' \
    INPUT_TIMEOUT=1 INPUT_EXECUTE=false RUNNER_TEMP="$tmp" GITHUB_ACTION_PATH="$root" \
    GITHUB_OUTPUT=/dev/null GITHUB_STEP_SUMMARY=/dev/null "$root/gate.sh" >"$tmp/out" 2>&1 || true
}

failed=0
for url in \
  http://weirkey.invalid \
  HTTP://weirkey.invalid:8000 \
  http://127.0.0.1@weirkey.invalid \
  http://localhost.weirkey.invalid \
  http://127.0.0.1.weirkey.invalid:8000 \
  "http://localhost:8000 http://weirkey.invalid" \
  ftp://weirkey.invalid \
  weirkey.invalid \
  "" \
  " https://weirkey.invalid" \
  $'http://127.0.0.1:8000\n'; do
  run "$url"
  if [[ -e "$tmp/uv-called" ]] || ! grep -q '^::error::api-url must be' "$tmp/out"; then
    echo "not refused before install: '$url'"
    failed=1
  fi
done
for url in \
  https://weirkey.example.com \
  HTTPS://weirkey.example.com/base \
  http://127.0.0.1:8000 \
  http://localhost \
  http://LOCALHOST:8000/ \
  "http://[::1]:8000/api"; do
  run "$url"
  if [[ ! -e "$tmp/uv-called" ]]; then
    echo "refused: '$url'"
    failed=1
  fi
done
if [[ -e "$tmp/path-uv-called" ]]; then
  echo "gate.sh ran the uv on PATH instead of WEIRKEY_UV"
  failed=1
fi
exit "$failed"
