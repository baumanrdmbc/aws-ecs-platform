#!/usr/bin/env bash
set -euo pipefail
export AWS_DEFAULT_OUTPUT=json
p=$(terraform -chdir=foundation output -json platform)
export AWS_DEFAULT_REGION=$(jq -r .region <<<"$p")
cluster=$(jq -r .cluster <<<"$p")
name=$(jq -r .name <<<"$p")
aws ecs wait services-stable --cluster "$cluster" --services "$name"
tasks=$(aws ecs list-tasks --cluster "$cluster" --service-name "$name")
mapfile -t ids < <(jq -r '.taskArns[]' <<<"$tasks")
(( ${#ids[@]} >= 2 ))
aws ecs describe-tasks --cluster "$cluster" --tasks "${ids[@]}" | jq -e '[.tasks[]|select(.lastStatus=="RUNNING")|.availabilityZone]|unique|length >= 2'
curl -fsS --retry 5 --retry-all-errors --max-time 8 "$(jq -r .url <<<"$p")" | jq -e '.database == "platform" and (.release|length)>0'
