# Weirkey gate

Make a GitHub workflow ask [Weirkey](https://github.com/Worked-Fine-In-Dev/weirkey) before it
changes anything. The step submits a request, waits for policy or a human to decide, and passes
only if the request is approved. A denial fails the step. If nobody decides within `timeout`
seconds, or the job is cancelled, the request is cancelled too, so a late approval can't grant
access to a pipeline that has stopped.

```yaml
- uses: Worked-Fine-In-Dev/weirkey-gate@v2   # pin a commit SHA in production
  with:
    api-url: https://weirkey.example.com
    token: ${{ secrets.WEIRKEY_TOKEN }}
    request: Deploy web ${{ github.sha }} to production
    system: ${{ vars.WEIRKEY_PROD_SYSTEM }}
    action: kubernetes.rollout_restart
    resources: |
      deployment/web
    timeout: "1800"          # default 3600
    # execute: "true"        # have Weirkey make the change; pass once it has
```

Give `system`, `action` and `resources` for the change the workflow makes, so the approval names
that change. With `execute: "true"`, Weirkey makes the change itself, so you may leave them out
and let Weirkey propose the scope from `request`. Without `execute`, a scope proposed from text
could be a different change that policy allows, for example a read in staging, so the step
refuses to run without them.

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `api-url` | yes | | Weirkey API URL: `https://`, or `http://` to localhost, 127.0.0.1 or [::1] |
| `token` | yes | | Weirkey API token for this pipeline, from a secret |
| `request` | yes | | What the pipeline is about to do, in plain language |
| `system` | unless `execute` | | Target system id |
| `action` | unless `execute` | | Scoped action, e.g. `kubernetes.rollout_restart` |
| `resources` | unless `execute` | | Resources the action touches, one per line |
| `params` | no | | Scope parameters as `key=value`, one per line |
| `duration` | no | `3600` | Seconds the approval stays valid |
| `justification` | no | link to the run | Why |
| `timeout` | no | `3600` | Seconds to wait before cancelling the request and failing |
| `execute` | no | `false` | `true`: Weirkey makes the approved change; pass once done |

Outputs are `request-id` and `status` (`approved`, `denied`, `cancelled`, `completed`, ...), and
the decision goes in the job summary. Logs show the request id, status, scope and policy
reasons, never approver comments, with workflow commands paused so caller text in them is not
acted on.

## Data

The action sends its inputs and the token only to the Weirkey server at `api-url`, which you
run. Apart from downloading the pinned packages from PyPI, it contacts nothing else: no data goes
to Worked Fine In Dev, and there is no telemetry.

## Security

- The step refuses any `api-url` other than `https://`, or `http://` to localhost, 127.0.0.1 or
  [::1], before installing or contacting anything, so the token and the decision never cross a
  network unencrypted. For `http://` the CLI also ignores any proxy set in the job's environment
  (`HTTP_PROXY`, `ALL_PROXY` and the like), which would otherwise receive them in clear text.
- The token is masked, and inputs reach the script as environment variables, never interpolated
  into shell code.
- Use a token for a dedicated pipeline actor. Weirkey never lets a requester approve its own
  request, so the pipeline can't approve itself.
- The `weirkey` CLI and all its dependencies are installed from PyPI at the exact versions and
  hashes in `requirements.txt`, wheels only, so nothing is resolved or built next to the token.
  Each action release pins one CLI release, which has
  [PyPI attestations](https://pypi.org/project/weirkey/#files).
- Report vulnerabilities privately, as described in [SECURITY.md](SECURITY.md).

Any other CI system can run the same check with the CLI (`pip install weirkey`):
`weirkey gate "deploy web" --system $SYS --action ... --resource ... --timeout 1800`, which
exits 0 only when the request is approved for that scope.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Contributions need the same Contributor License
Agreement as Weirkey; the CLA Assistant bot asks for it on your first pull request.

## License

Apache-2.0. Weirkey is a trademark of Worked Fine In Dev LLC.
