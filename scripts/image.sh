#!/usr/bin/env bash
set -euo pipefail
: "${REPOSITORY:?Set the ECR repository URI}" "${TAG:?Set the immutable source tag}"
name=${REPOSITORY#*/}
error_file=$(mktemp)
trap 'rm -f "$error_file"' EXIT
if ! digest=$(aws ecr describe-images --repository-name "$name" --image-ids imageTag="$TAG" --query 'imageDetails[0].imageDigest' --output text 2>"$error_file"); then
  grep -q ImageNotFoundException "$error_file" || { cat "$error_file" >&2; exit 1; }
  aws ecr get-login-password | docker login --username AWS --password-stdin "${REPOSITORY%%/*}" >&2
  docker build --platform linux/amd64 -t "$REPOSITORY:$TAG" app >&2
  docker push "$REPOSITORY:$TAG" >&2
  digest=$(aws ecr describe-images --repository-name "$name" --image-ids imageTag="$TAG" --query 'imageDetails[0].imageDigest' --output text)
fi
[[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
printf '%s\n' "$digest"
