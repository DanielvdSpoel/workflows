# workflows

Shared GitHub Actions workflows for Daniël's repos. A repo keeps only a small caller file;
the logic lives here once.

| | What |
|---|---|
| `.github/workflows/claude-review.yml` | Claude code review on pull requests |
| `.github/workflows/review.yml` | Claude review of PRs to this repo, using `claude-review.yml` from `main` |
| `.github/workflows/android-release.yml` | Signs an app bundle that the repo built; optionally sends its mapping file to Sentry and the bundle to Google Play |
| `.github/workflows/test.yml` | Tests for the scripts here, without secrets |
| `.github/actions/sign-android-bundle` | Signs and verifies an `.aab` with the upload key from the environment; used by `android-release.yml` |
| `.github/actions/openbao-secrets` | Fetch secrets from OpenBao: joins the tailnet (ephemeral `tag:ci`), logs in with the job's GitHub OIDC token, exports masked env vars, leaves the tailnet |

No secrets are stored in GitHub. Secrets live in OpenBao, and OpenBao decides who gets
what from the claims in GitHub's OIDC token. The roles and policies are set up in
`upcloud-cluster` (`infrastructure/openbao/README.md`, "CI: GitHub Actions"):

| OpenBao role | Accepts | Reads |
|---|---|---|
| `<repo>` | any workflow run in `DanielvdSpoel/<repo>` | `secret/<repo>/ci/*` |
| `shared` | a workflow listed in `SHARED_WORKFLOWS` (now only `claude-review.yml`), from **this repo's `main`**, called by one of the listed repos | `secret/ci/shared/*` (Claude token) |
| `<repo>-release` | only `android-release.yml` from **this repo's `main`**, called by `<repo>` from its own `main`, started by hand (`workflow_dispatch`) | `secret/<repo>/release/*` (the app's upload key), `secret/ci/android-release/*` (Play and Sentry upload, the same for all apps) |

So a branch that edits its caller file or copies a workflow can't get the shared or release keys:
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
        secret/data/myrepo/ci/SENTRY_AUTH_TOKEN value | SENTRY_AUTH_TOKEN ;
        secret/data/myrepo/ci/OTHER_KEY value | OTHER_KEY
```

Several keys need a `;` between them; a new line alone is not enough.

## Android releases

`android-release.yml` signs and publishes; it never builds. The app's own repo builds the bundle without a signing
config, so no app code, Gradle plugin or npm package runs where the signing key can be read. To add an app:

1. **OpenBao role**: have `<repo>-release` made in `upcloud-cluster` (`setup.sh`, see the table above).
2. **The app's upload key**, in the vault UI under the repo, folder `release`. Not `prod`: the app's pods can read that.

   | Key | Value |
   |---|---|
   | `ANDROID_UPLOAD_KEYSTORE_B64` | `base64 -w0 upload.jks` |
   | `ANDROID_UPLOAD_KEYSTORE_PASSWORD` | the password of the keystore |

   The keystore must be PKCS12, which is what `keytool` makes: it has one password for the keystore and the key. The
   alias isn't secret, so it is an input (`key-alias`, `upload` by default).

   Two more keys are the same for all apps, so they exist once, in `secret/ci/android-release/`:

   | Key | Value | For a new app |
   |---|---|---|
   | `PLAY_SERVICE_ACCOUNT_JSON` | key file of the service account that uploads, on one line (`jq -c . key.json`) | give that account access to the app in Play Console, "Release to testing tracks" only |
   | `SENTRY_AUTH_TOKEN` | an organization token of Sentry (it starts with `sntrys_`); the workflow sends it only to the server that made it | nothing, if its project is in that organization |

3. **Caller workflow** in the app's repo, `workflow_dispatch` only. One job builds the bundle **unsigned** and uploads
   it as an artifact, with `mapping.txt` next to it if R8 is on; the next job calls `android-release.yml`. The example
   and all inputs are at the top of that file.
4. **versionCode**: Google Play takes every versionCode once. The caller has to raise it for every release.
5. **First release**: Google's API can't create an app or take its first bundle. Run without `play-track` and upload the
   bundle from the artifact `signed-bundle` by hand. Until the app is published, the API takes only draft releases
   ("Only releases with status draft may be created on draft app"): use `play-status: draft` and roll it out in Play
   Console.

The signing script has a test that makes its own throwaway keys: `.github/actions/sign-android-bundle/sign.test.sh`,
with an unsigned `.aab` as an optional argument to try it on a real bundle.
