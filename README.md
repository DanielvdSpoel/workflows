# workflows

Shared GitHub Actions workflows for Daniël's repos. A repo keeps only a small caller file;
the logic lives here once.

| | What |
|---|---|
| `.github/workflows/claude-review.yml` | Claude code review on pull requests |
| `.github/workflows/review.yml` | Claude review of PRs to this repo, using `claude-review.yml` from `main` |
| `.github/actions/openbao-secrets` | Fetch secrets from OpenBao: joins the tailnet (ephemeral `tag:ci`), logs in with the job's GitHub OIDC token, exports masked env vars, leaves the tailnet |

No secrets are stored in GitHub. Secrets live in OpenBao, and OpenBao decides who gets
what from the claims in GitHub's OIDC token. The roles and policies are set up in
`upcloud-cluster` (`infrastructure/openbao/README.md`, "CI: GitHub Actions"):

| OpenBao role | Accepts | Reads |
|---|---|---|
| `<repo>` | any workflow run in `DanielvdSpoel/<repo>` | `secret/<repo>/ci/*` |
| `shared` | a workflow listed in `SHARED_WORKFLOWS` (now only `claude-review.yml`), from **this repo's `main`**, called by one of the listed repos | `secret/ci/shared/*` (Claude token) |

So a branch that edits its caller file or copies a workflow can't get the shared keys:
OpenBao checks `job_workflow_ref` (which workflow file, at which ref, is actually running). That makes **`main` of this repo trusted**: keep it protected and review
every change, including Renovate bumps of the actions pinned here.

The role matches exact `job_workflow_ref` values, not a pattern: OpenBao's `*` also matches
`@` and `/`, so a branch named `x@refs/heads/main` would pass a glob. A new workflow here
that needs `secret/ci/shared/*` must be added to `SHARED_WORKFLOWS` in `setup.sh` first.

This repo is public so public repos can use it too. Anyone can call these workflows, but
OpenBao and Tailscale only accept `DanielvdSpoel/*` repos, and only repos listed in
`setup.sh`.

## Using it in a repo

1. Add the repo to `GITHUB_CI_REPOS` in `upcloud-cluster/infrastructure/openbao/ops/setup.sh`
   and re-run it (as `daniel-admin`).
2. Add a caller workflow (example at the top of `claude-review.yml`; pass the repo's own
   review instructions as `prompt`).

Repo-specific CI keys (e.g. a Sentry token for tests) go in `secret/<repo>/ci/` and are read
in the repo's own workflow:

```yaml
permissions: { contents: read, id-token: write }
steps:
  - uses: DanielvdSpoel/workflows/.github/actions/openbao-secrets@main
    with:
      secrets: |
        secret/data/myrepo/ci/SENTRY_AUTH_TOKEN value | SENTRY_AUTH_TOKEN
```
