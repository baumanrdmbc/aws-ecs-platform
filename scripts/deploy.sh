#!/usr/bin/env bash
set -euo pipefail
export AWS_DEFAULT_OUTPUT=json
export TF_VAR_image_tag=$(git rev-parse HEAD)
test -z "$(git status --porcelain -- app)" || { echo "Commit app changes before deploying."; exit 1; }
terraform -chdir=foundation init
terraform -chdir=foundation apply
platform=$(terraform -chdir=foundation output -json platform)
export AWS_DEFAULT_REGION=$(jq -r .region <<<"$platform")
export REPOSITORY=$(jq -r .repo <<<"$platform") TAG=$TF_VAR_image_tag
digest=$(bash scripts/image.sh)
cluster=$(jq -r .cluster <<<"$platform")
network=$(jq -c '{awsvpcConfiguration:{subnets:.subnets,securityGroups:[.task_sg],assignPublicIp:"DISABLED"}}' <<<"$platform")
task=$(aws ecs run-task --cluster "$cluster" --launch-type FARGATE --task-definition "$(jq -r .bootstrap <<<"$platform")" --network-configuration "$network" --output json)
jq -e '.failures == [] and (.tasks|length)==1' <<<"$task" > /dev/null || { echo "$task"; exit 1; }
arn=$(jq -r '.tasks[0].taskArn' <<<"$task")
aws ecs wait tasks-stopped --cluster "$cluster" --tasks "$arn"
result=$(aws ecs describe-tasks --cluster "$cluster" --tasks "$arn")
jq -e '.tasks[0].containers[0].exitCode == 0' <<<"$result" > /dev/null || { jq '.tasks[0]|{stoppedReason,containers}' <<<"$result"; exit 1; }
# Keep the exact initial image available to subsequent service plans and teardown.
jq -n --arg image_digest "$digest" '{image_digest:$image_digest}' > service/image.auto.tfvars.json
terraform -chdir=service init
terraform -chdir=service apply
bash scripts/verify.sh
