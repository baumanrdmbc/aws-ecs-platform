# Release evidence

[Verified GitHub Actions run](https://github.com/baumanrdmbc/aws-ecs-platform/actions/runs/46994488073/job/143870055360)

| Environment | Candidate health | Sampled requests | Failed requests | Start to confirmed healthy baseline |
|---|---:|---:|---:|---:|
| Docker Compose, HAProxy, PostgreSQL 16 | HTTP 503 | 15 | 0 | 15.11 s |

The final interval includes candidate startup, health checks, removal and the final SQL-backed response. The measurements represent one run on a GitHub runner.

Run `make demo` or open the **Send traffic during a failed health check** job in GitHub Actions. The end of the log contains a JSON result. The workflow also uploads the individual client samples and the summary.

A local pass requires a PostgreSQL result from the stable container, a direct candidate health response of 503, a failed 503 check recorded by HAProxy, and successful client samples through the proxy. The driver then removes the rejected candidate. Live AWS measurements are collected separately by the manually dispatched release workflow.
