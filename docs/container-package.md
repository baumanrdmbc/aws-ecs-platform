# Download the tested container

The GitHub Container Registry package contains the app used by this release lab. It is a learning/demo HTTP service, not a production application.

- [Package and published versions](https://github.com/baumanrdmbc/aws-ecs-platform/pkgs/container/aws-ecs-platform)
- [Build, test and publish runs](https://github.com/baumanrdmbc/aws-ecs-platform/actions/workflows/package.yml)

## Try the image

On a machine with Docker and Linux containers enabled:

```sh
docker pull ghcr.io/baumanrdmbc/aws-ecs-platform:edge
docker run --rm -p 127.0.0.1:8080:8080 ghcr.io/baumanrdmbc/aws-ecs-platform:edge
```

Open `http://localhost:8080/health`. The process health check returns HTTP 200. The `/` route also needs PostgreSQL and connection settings; it returns 503 without a configured database. Use `make demo` in the repository for the complete database-backed traffic test.

## Tags and reproducibility

| Tag or reference | Meaning |
|---|---|
| `edge` | Moving tag from a successful main-branch package run |
| `sha-<full-commit-sha>` | Image associated with that source commit |
| `0.1.0`, etc. | Version tag published when a `v0.1.0` Git tag runs successfully |
| `@sha256:<digest>` | Exact immutable image bytes; copy the pull command from the run summary |

Version tags must have the form `vMAJOR.MINOR.PATCH` and point into main's history. There is no `latest` tag: use an explicit version, commit tag, or digest.

## What the workflow proves

1. Runs the release-decision unit tests.
2. Builds the application and runs the existing HAProxy/PostgreSQL traffic drill.
3. Transfers that tested image between jobs as a short-lived artifact; the publishing job does not rebuild it.
4. Uses the job-scoped `GITHUB_TOKEN` to publish to GHCR. Pull requests never publish, and the verification job has no package-write permission.
5. Pulls the published digest and verifies `/health` returns HTTP 200.

Traffic samples and the drill summary are retained for 14 days in `package-traffic-evidence`. The image-transfer artifact expires after one day. The run summary records the source commit, tags and immutable pull reference. A successful health check alone does not prove database connectivity; the earlier full traffic drill tests that separately.

This workflow does not deploy to AWS or use AWS credentials. The separate manual AWS release workflow still publishes to ECR and controls ECS rollouts.

## Public access

GHCR initially creates personal-account packages as private, even when source code is public. The owner must set this package's visibility to **Public** in package settings before anonymous users can pull it. If a public pull reports `denied`, check visibility and the published tag before investigating Docker itself.
