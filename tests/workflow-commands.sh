#!/usr/bin/env bash
# The request's scope (resources, params, request text) is caller text, and gate.sh prints it to
# the log. The runner must not act on workflow commands in it, so everything the CLI and jq print
# sits between `::stop-commands::<token>` and `::<token>::` on stdout, with a fresh random token
# each run, after the token is masked. The CLI is a stub that prints such commands on stdout and stderr.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# WEIRKEY_UV: `uv venv <dir>` creates <dir>/bin/python, the stub CLI; `uv pip install` does nothing.
cat >"$tmp/uv" <<'UV'
#!/usr/bin/env bash
if [[ "$1" == venv ]]; then
  dir="${!#}"
  mkdir -p "$dir/bin"
  cp "$STUB_CLI" "$dir/bin/python"
fi
UV
cat >"$tmp/cli" <<'CLI'
#!/usr/bin/env bash
evil='##[stop-commands]x ::warning::x'
echo "error: bad resource $evil" >&2
echo "::warning::from stderr" >&2
[[ "$STUB_MODE" == fail ]] && exit 2
jq -n --arg r "deployment/web $evil" --arg p "k=::warning::x" \
  '{id: "req-1", status: "approved", system_id: "s", scope: {resources: [$r, "::warning::x"], params: {k: $p}}, decisions: []}'
CLI
chmod +x "$tmp/uv" "$tmp/cli"

run() {
  STUB_CLI="$tmp/cli" STUB_MODE="$1" WEIRKEY_UV="$tmp/uv" WEIRKEY_API_URL=http://127.0.0.1:8000 \
    WEIRKEY_TOKEN=t INPUT_REQUEST=r INPUT_SYSTEM=s INPUT_ACTION=a \
    INPUT_RESOURCES='deployment/web ##[stop-commands]x ::warning::x' INPUT_PARAMS='k=::warning::x' \
    INPUT_DURATION=60 INPUT_JUSTIFICATION='' INPUT_TIMEOUT=1 INPUT_EXECUTE=false RUNNER_TEMP="$tmp" \
    GITHUB_ACTION_PATH="$root" GITHUB_OUTPUT=/dev/null GITHUB_STEP_SUMMARY=/dev/null \
    "$root/gate.sh" >"$tmp/out" 2>"$tmp/err" || true
}

failed=0
# Sets `token` to the run's token, after checking that every line holding a workflow command is the mask,
# the stop, or a line between the stop and the resume.
check() {
  local mode="$1" state=before line
  token=""
  while IFS= read -r line; do
    if [[ "$state" == before && "$line" == "::add-mask::t" ]]; then continue; fi
    if [[ "$state" == before && "$line" =~ ^::stop-commands::([0-9a-f]{32})$ ]]; then
      token=${BASH_REMATCH[1]}
      state=stopped
    elif [[ "$state" == stopped && -n "$token" && "$line" == "::$token::" ]]; then
      state=resumed
    elif [[ "$state" != stopped && ( "$line" == *"##["* || "$line" == *"::"* ) ]]; then
      echo "$mode: workflow command outside stop-commands: $line" >&2
      failed=1
    fi
  done <"$tmp/out"
  if [[ "$state" != resumed ]]; then
    echo "$mode: no ::stop-commands::<32 hex>, then ::<token>:: (ended $state)" >&2
    cat "$tmp/out" >&2
    failed=1
  fi
  # The runner reads stderr apart from stdout and can reorder it around the stop and resume.
  if [[ -s "$tmp/err" ]]; then
    echo "$mode: gate.sh wrote to stderr, outside the stdout stop-commands window:" >&2
    cat "$tmp/err" >&2
    failed=1
  fi
  if ! grep -q '##\[stop-commands\]x' "$tmp/out"; then
    echo "$mode: the stub CLI's output is missing from the log" >&2
    failed=1
  fi
}

run ok
check ok
first=$token
run fail
check fail
second=$token
if [[ -n "$first" && "$first" == "$second" ]]; then
  echo "the stop-commands token is the same on every run" >&2
  failed=1
fi
exit "$failed"
