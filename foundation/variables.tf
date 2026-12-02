variable "region" {
  type    = string
  default = "us-east-2"
}
variable "account_id" { type = string }
variable "zone_id" { type = string }
variable "hostname" { type = string }
variable "alert_email" { type = string }
variable "budget_usd" {
  type    = number
  default = 5
}
variable "github_oidc_provider_arn" {
  type        = string
  description = "Existing account-wide token.actions.githubusercontent.com OIDC provider ARN with sts.amazonaws.com audience."
}
variable "image_tag" { type = string }
