#!/usr/bin/env bash
# Runs `weirkey gate` from the `weirkey` release pinned in requirements.txt. Inputs arrive as
# environment variables, never interpolated into the script.
set -euo pipefail

echo "::add-mask::$WEIRKEY_TOKEN"

# The CLI sends the token with every call and trusts the answer, so only https://, or http:// to
# this machine. Checked before anything is installed or contacted.
# Lowercased with tr, not ${,,}, which macOS's Bash 3.2 lacks; the x keeps trailing newlines.
api_url=$(printf '%sx' "$WEIRKEY_API_URL" | tr '[:upper:]' '[:lower:]')
api_url=${api_url%x}
if [[ ! "$api_url" =~ ^https://[^[:space:]]+$ &&
  ! "$api_url" =~ ^http://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]*)?([/?#][^[:space:]]*)?$ ]]; then
  echo "::error::api-url must be https://, or http:// to localhost, 127.0.0.1 or [::1]"
  exit 1
fi

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

# Without `execute` the workflow makes the change itself, so the approval must name that change:
# a scope proposed from `request` could be a different one that policy allows.
if [[ "$INPUT_EXECUTE" != "true" && ( -z "$INPUT_SYSTEM" || -z "$INPUT_ACTION" || -z "${INPUT_RESOURCES//[[:space:]]/}" ) ]]; then
  echo "::error::without execute: true, the gate needs system, action and resources"
  exit 1
fi

args=(gate --timeout "$INPUT_TIMEOUT" --json)
if [[ -n "$INPUT_JUSTIFICATION" ]]; then args+=(--justification "$INPUT_JUSTIFICATION"); fi
if [[ -n "$INPUT_SYSTEM" ]]; then args+=(--system "$INPUT_SYSTEM"); fi
if [[ -n "$INPUT_ACTION" ]]; then args+=(--action "$INPUT_ACTION" --duration "$INPUT_DURATION"); fi
# Passed even without `action`, so the CLI rejects them instead of the gate silently dropping them.
while IFS= read -r line; do
  line=$(trim "$line")
  if [[ -n "$line" ]]; then args+=(--resource "$line"); fi
done <<<"$INPUT_RESOURCES"
while IFS= read -r line; do
  line=$(trim "$line")
  if [[ -n "$line" ]]; then args+=(--param "$line"); fi
done <<<"$INPUT_PARAMS"
if [[ "$INPUT_EXECUTE" == "true" ]]; then args+=(--execute); fi
# `--` so request text starting with a dash (e.g. "--help") is never read as an option.
args+=(-- "$INPUT_REQUEST")

# This script holds the Weirkey token, so nothing is resolved or built here: the CLI and its
# dependencies come from requirements.txt (exact versions and hashes, wheels only), from PyPI
# whatever uv config or index the job's checkout or environment sets.
unset UV_CONFIG_FILE UV_NO_INDEX UV_OFFLINE UV_INDEX UV_INDEX_URL UV_DEFAULT_INDEX \
  UV_EXTRA_INDEX_URL UV_FIND_LINKS
# The uv setup-uv installed, by absolute path, not whichever `uv` comes first on PATH. On Windows
# it is C:\...\uv.exe, which Bash would look up on PATH as a name: it runs only paths with a "/".
uv="${WEIRKEY_UV//\\//}"
venv="$RUNNER_TEMP/weirkey-gate-venv-$$"
"$uv" venv --quiet --no-config --python '>=3.12' "$venv"
"$uv" pip install --quiet --no-config --default-index https://pypi.org/simple \
  --python "$venv" --require-hashes --no-deps --no-build -r "$GITHUB_ACTION_PATH/requirements.txt"
py="$venv/bin/python"
[[ -x "$py" ]] || py="$venv/Scripts/python.exe"

out="$RUNNER_TEMP/weirkey-gate-$$.json"
# The CLI's messages and the scope printed below hold caller text, so the runner must not act on
# workflow commands in them (e.g. a `##[stop-commands]` that hides later masking). Pause commands
# under a fresh random token, which the caller cannot know in advance, until this script exits.
# The runner reads stderr and stdout separately and can reorder them, so stderr joins stdout here.
exec 2>&1
resume=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
[[ "$resume" =~ ^[0-9a-f]{32}$ ]] || { echo "::error::could not read /dev/urandom"; exit 1; }
echo "::stop-commands::$resume"
trap 'echo "::$resume::"' EXIT
# Cancelling a job signals this script, not its children, so pass the signal on: `weirkey gate`
# then cancels the request. Keep waiting until it has exited.
# Plain http:// is allowed only because it stays on this machine, but the CLI's HTTP client would
# still send it, token included, through HTTP_PROXY or ALL_PROXY. So for http:// the CLI gets no
# proxy; NO_PROXY=* also stops Python falling back to the Windows or macOS system proxy settings.
# The install above keeps the job's proxy, and so does an https:// api-url.
(
  if [[ "$api_url" == http://* ]]; then
    unset HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy
    export NO_PROXY='*' no_proxy='*'
  fi
  exec "$py" -P -m weirkey "${args[@]}"
) >"$out" &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null || true' INT TERM
code=0
while true; do
  wait "$pid" && code=0 || code=$?
  kill -0 "$pid" 2>/dev/null || break
done
trap - INT TERM

if id=$(jq -r '.id // empty' "$out" 2>/dev/null) && [[ -n "$id" ]]; then
  status=$(jq -r '.status' "$out")
  # The full request is visible to anyone who can read the logs; print only what the run needs.
  jq '{id, status, system_id, scope, policy: (.decisions[-1] // null | if . then {outcome, reasons} else null end)}' "$out"
  {
    echo "request-id=$id"
    echo "status=$status"
  } >>"$GITHUB_OUTPUT"
  jq -r '"Weirkey request `\(.id)`: **\(.status)**"
    + (if (.decisions | length) > 0 then " (policy: \(.decisions[-1].reasons | join("; ")))" else "" end)' \
    "$out" >>"$GITHUB_STEP_SUMMARY"
fi
rm -f "$out"
exit "$code"
