# Copy to terraform.tfvars and substitute your sandbox values.
region                   = "us-east-2"
account_id               = "123456789012"
zone_id                  = "Z_REPLACE_WITH_PUBLIC_ZONE"
hostname                 = "ecs-lab.example.com"
alert_email              = "operator@example.com"
github_oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
budget_usd               = 5
