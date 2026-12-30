#!/usr/bin/env bash
# gate.sh must refuse an api-url that would send the token unencrypted before it runs anything,
# and pass a safe one on to the install. The uv setup-uv installed (WEIRKEY_UV) is a stub that
# records that it was called; a `uv` on PATH must never run. For a loopback http:// api-url, the CLI
# must run without the job's proxy, while the install keeps it.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/setup-uv" "$tmp/setup-uv-ok"
printf '#!/usr/bin/env bash\ntouch "%s/uv-called"\nexit 1\n' "$tmp" >"$tmp/setup-uv/uv"
printf '#!/usr/bin/env bash\ntouch "%s/path-uv-called"\nexit 1\n' "$tmp" >"$tmp/bin/uv"
# A uv that "installs" a python which records the environment the CLI runs with.
cat >"$tmp/setup-uv-ok/uv" <<'STUB'
#!/usr/bin/env bash
env >"$RUNNER_TEMP/uv-env"
if [[ $1 == venv ]]; then
  venv=${*: -1}
  mkdir -p "$venv/bin"
  printf '#!/usr/bin/env bash\nenv >"%s/cli-env"\n' "$RUNNER_TEMP" >"$venv/bin/python"
  chmod +x "$venv/bin/python"
fi
STUB
chmod +x "$tmp/setup-uv/uv" "$tmp/setup-uv-ok/uv" "$tmp/bin/uv"
uv_stub="$tmp/setup-uv/uv"

run() {
  rm -f "$tmp/uv-called"
  PATH="$tmp/bin:$PATH" WEIRKEY_UV="$uv_stub" WEIRKEY_API_URL="$1" WEIRKEY_TOKEN=t INPUT_REQUEST=r INPUT_SYSTEM=s \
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

uv_stub="$tmp/setup-uv-ok/uv"
proxy_vars=(HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy)
for var in "${proxy_vars[@]}"; do export "$var=http://proxy.invalid:1"; done
export NO_PROXY=weirkey.example.com no_proxy=weirkey.example.com
for url in http://localhost:8000 HTTP://LOCALHOST http://127.0.0.1:8000/ "http://[::1]:8000"; do
  rm -f "$tmp/cli-env" "$tmp/uv-env"
  run "$url"
  if [[ ! -e "$tmp/cli-env" ]]; then
    echo "CLI did not run for '$url'"
    failed=1
    continue
  fi
  for var in "${proxy_vars[@]}"; do
    if grep -q "^$var=" "$tmp/cli-env"; then
      echo "CLI ran with $var for '$url'"
      failed=1
    fi
  done
  if ! grep -qx 'NO_PROXY=\*' "$tmp/cli-env" || ! grep -qx 'no_proxy=\*' "$tmp/cli-env"; then
    echo "CLI ran without NO_PROXY=* for '$url'"
    failed=1
  fi
  if ! grep -qx 'HTTP_PROXY=http://proxy.invalid:1' "$tmp/uv-env"; then
    echo "install lost the job's proxy for '$url'"
    failed=1
  fi
done
rm -f "$tmp/cli-env"
run https://weirkey.example.com
if ! grep -qx 'HTTPS_PROXY=http://proxy.invalid:1' "$tmp/cli-env" ||
  ! grep -qx 'NO_PROXY=weirkey.example.com' "$tmp/cli-env"; then
  echo "CLI lost the job's proxy settings for an https:// api-url"
  failed=1
fi
unset "${proxy_vars[@]}" NO_PROXY no_proxy

if [[ -e "$tmp/path-uv-called" ]]; then
  echo "gate.sh ran the uv on PATH instead of WEIRKEY_UV"
  failed=1
fi
exit "$failed"
