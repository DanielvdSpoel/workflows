# workflows

Shared GitHub Actions workflows for Daniël's repos. A repo keeps only a small caller file;
the logic lives here once.

| | What |
|---|---|
| `.github/workflows/claude-review.yml` | Claude code review on pull requests |
| `.github/workflows/android-release.yml` | Signed Android AAB, optionally uploaded to Google Play |
| `.github/actions/openbao-secrets` | Fetch secrets from OpenBao: joins the tailnet (ephemeral `tag:ci`), logs in with the job's GitHub OIDC token, exports masked env vars, leaves the tailnet |

No secrets are stored in GitHub. Secrets live in OpenBao, and OpenBao decides who gets
what from the claims in GitHub's OIDC token. The roles and policies are set up in
`upcloud-cluster` (`infrastructure/openbao/README.md`, "CI: GitHub Actions"):

| OpenBao role | Accepts | Reads |
|---|---|---|
| `<repo>` | any workflow run in `DanielvdSpoel/<repo>` | `secret/<repo>/ci/*` |
| `shared` | a workflow from **this repo's `main`**, called by one of the listed repos | `secret/ci/shared/*` (Claude token) |
| `<repo>-release` | the same, and only in `<repo>`'s GitHub Environment `release` | `secret/<repo>/ci/*`, `secret/<repo>/release/*` (signing keys) |

So a branch that edits its caller file or copies a workflow can't get the shared or
release keys: OpenBao checks `job_workflow_ref` (which workflow file, at which ref, is
actually running). That makes **`main` of this repo trusted**: keep it protected and review
every change, including Renovate bumps of the actions pinned here.

This repo is public so public repos can use it too. Anyone can call these workflows, but
OpenBao and Tailscale only accept `DanielvdSpoel/*` repos, and only repos listed in
`setup.sh`.

## Using it in a repo

1. Add the repo to `GITHUB_CI_REPOS` in `upcloud-cluster/infrastructure/openbao/ops/setup.sh`
   and re-run it (as `daniel-admin`).
2. Add a caller workflow (examples at the top of each workflow file).
3. For releases: repo → Settings → Environments → `release`, deployment branches and tags
   = `main` and `v*` tags (optionally a required reviewer). Then add the keys in the vault UI
   under the repo, env `release`: `ANDROID_KEYSTORE_BASE64` (`base64 -w0 release.jks`),
   `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, and
   `PLAY_SERVICE_ACCOUNT_JSON` for Play uploads.

The app's signing config reads the environment:

```kotlin
signingConfigs {
    create("release") {
        System.getenv("ANDROID_KEYSTORE_PATH")?.let { storeFile = file(it) }
        storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        keyAlias = System.getenv("ANDROID_KEY_ALIAS")
        keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
    }
}
```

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
