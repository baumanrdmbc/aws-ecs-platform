# ECS release lab

Can the service still answer a database-backed HTTPS request while a bad release is being rejected? This lab puts two Fargate tasks behind an Application Load Balancer, rolls out a candidate that returns HTTP 503 on its health check, and records what a client actually receives.

**[Start with the measured container drill](docs/evidence.md).** The GitHub check runs real HTTP requests through HAProxy to a container querying PostgreSQL. The AWS version uses an ALB, an ECS rolling deployment with circuit-breaker rollback, and Multi-AZ RDS. Running the GitHub check incurs no AWS resource charges.

```mermaid
flowchart TD
    C["HTTPS client"] --> D["Route 53 alias"]
    D --> L["Public ALB · TLS on 443"]
    L --> A["Private Fargate task · AZ A"]
    L --> B["Private Fargate task · AZ B"]
    A --> P["Private PostgreSQL writer · TLS on 5432"]
    B --> P
    P --> S["Multi-AZ standby"]
```

## Follow a request

| Hop | Control | First piece of evidence |
|---|---|---|
| DNS → ALB | Public Route 53 alias, ACM certificate, HTTPS listener on 443 | Resolve the lab hostname and check the TLS hostname and chain |
| ALB → task | IP target group on 8080. Task security group admits 8080 from the ALB group | Target health reason and `/health` response |
| Task → RDS | Database group admits TCP 5432 only from the task group. Database subnets have local routing only | `/` reports the release and database name after a TLS-verified SQL query |
| Task startup → AWS APIs | Each private task subnet uses a NAT gateway in its own AZ | Task stopped reason, image pull errors and CloudWatch container logs |

A healthy `/health` means the process can serve traffic. A successful `/` also requires working DNS, TLS, IAM database authentication and PostgreSQL connectivity. This distinction matters when the database fails but the web process still responds.

## Run it without AWS

With Docker Compose v2, GNU Make and Python 3 installed:

```sh
make demo
```

The test starts a healthy release, sends requests to its database-backed route, brings up a failing candidate, and waits until HAProxy reports a 503 probe and marks the candidate down. The test driver removes the candidate and checks the stable release again. Local evidence stays in `evidence/requests.csv` and `evidence/summary.json`. GitHub preserves both in its **local-traffic-evidence** artifact. [Open GitHub Actions](https://github.com/baumanrdmbc/aws-ecs-platform/actions/workflows/check.yml)

## Download the container

The [container package workflow](https://github.com/baumanrdmbc/aws-ecs-platform/actions/workflows/package.yml) tests the app against PostgreSQL and HAProxy, then publishes that same image to [GitHub Container Registry](https://github.com/baumanrdmbc/aws-ecs-platform/pkgs/container/aws-ecs-platform). Commit tags and digest references identify what ran. Pull requests test without publishing.

```sh
docker pull ghcr.io/baumanrdmbc/aws-ecs-platform:edge
docker run --rm -p 127.0.0.1:8080:8080 ghcr.io/baumanrdmbc/aws-ecs-platform:edge
```

Open `http://localhost:8080/health` for a process health check. The `/` route also requires a configured database. [Package tags, evidence, and full usage notes](docs/container-package.md).

## Deploy the sandbox

Use an AWS sandbox, an **existing public Route 53 zone delegated to its authoritative servers**, an unused hostname in that zone, and an existing GitHub Actions IAM OIDC provider for `token.actions.githubusercontent.com` with audience `sts.amazonaws.com`. A delegated zone is required for ACM validation. Use Ubuntu or WSL with Docker, Terraform 1.12.2, AWS CLI v2, jq, Python 3, curl, Git and Make. Choose one operator and retain both local Terraform states until teardown.

1. Confirm the sandbox identity with `aws sts get-caller-identity`. Copy `foundation/example.tfvars` to `foundation/terraform.tfvars` and fill in your own values. Use an unused sandbox with no existing resources named `ecs-release-lab`.
2. Run `make deploy`. Review both interactive Terraform plans. The first creates the network, registry, TLS endpoint, RDS and identity resources. The script builds the checked-out app, pushes an immutable ECR tag and runs a one-time database login setup task. The second plan starts the ECS service using the image digest.
3. Confirm the SNS email. Run `make verify` to check that running tasks occupy two distinct AZs and that the public hostname returns a valid database response. Subsequent builds use the release workflow below.
4. When finished, run `make destroy` from the same clone using the same account. This discards the lab database, ECR images, logs and dashboard. The pre-existing hosted zone and account-wide OIDC provider remain under the account owner's control. If provisioning fails, keep both state files and complete teardown; closing a terminal does not stop charges.

The public listener can return a 503 during initial setup before the first healthy release. The rollback experiment begins only after a successful baseline.

## Run a real ECS rollout

Run `terraform -chdir=foundation output -json platform` locally. Set these GitHub **Actions repository variables** using the outputs:

| Variable | Output field |
|---|---|
| `AWS_REGION` | `region` |
| `AWS_DEPLOY_ROLE` | `deploy_role` |
| `ECR_REPOSITORY` | `repo` |
| `APP_URL` | `url` |

Open **Actions → AWS release → Run workflow** on `main`. Select **release** for a healthy deployment or **rollback-drill** to set `FAIL_HEALTH=1` on a new task revision. OIDC gives the workflow a temporary deployment role. It can pass the app and execution roles; the database administrator setup role is outside its scope.

The workflow samples the public database-backed route from before the service update until it verifies the stable revision and a successful response. In drill mode it requires evidence that the candidate failed and that the previous task definition resumed serving. A failed ordinary release fails the job. The artifact records sampled requests, failures and elapsed seconds to verified steady state. Convergence time can exceed customer-visible interruption. Sampling cannot establish what happened between requests.

## Budget

For a short Ohio demo, allow **roughly $0.30–$0.45/hour**, **$1.20–$1.80 for four hours**, or **$220–$330 for 730 hours** as an illustrative planning range before tax, significant traffic or excess CPU charges. Provisioning and teardown add time. Principal costs are two NAT gateways and their public IPs, the internet-facing ALB and its IPs, two 0.25-vCPU/0.5-GiB tasks, and a Multi-AZ `db.t4g.medium` PostgreSQL instance with storage. ECR, Secrets Manager, DNS queries, logs, alarms and data processing also contribute. Check current regional rates before approval. The account-wide monthly budget emails at 80% of the configured limit and cannot cap spending. Run `make cost` for a foundation estimate and include service task-hours separately.

[Pricing calculator](https://calculator.aws/) · [Fargate pricing](https://aws.amazon.com/fargate/pricing/) · [RDS PostgreSQL pricing](https://aws.amazon.com/rds/postgresql/pricing/) · [VPC pricing](https://aws.amazon.com/vpc/pricing/) · [Design decisions](DECISIONS.md)
