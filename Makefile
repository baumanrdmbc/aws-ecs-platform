.DEFAULT_GOAL := check
.PHONY: check demo deploy destroy verify cost
check:
	terraform fmt -recursive -check
	terraform -chdir=foundation init -backend=false
	terraform -chdir=foundation validate
	terraform -chdir=service init -backend=false
	terraform -chdir=service validate
	python3 -m compileall -q app scripts lab
	python3 -m unittest discover -s tests -v

demo:
	docker build -t ecs-release-lab:local app
	@set -e; trap 'docker compose -f lab/compose.yml down -v --remove-orphans' EXIT; python3 lab/drill.py

deploy:
	bash scripts/deploy.sh

verify:
	bash scripts/verify.sh

destroy:
	@if test -f service/terraform.tfstate; then terraform -chdir=service destroy; fi
	TF_VAR_image_tag=$$(git rev-parse HEAD) terraform -chdir=foundation destroy

cost:
	infracost breakdown --path foundation --show-skipped
