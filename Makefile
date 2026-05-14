.PHONY: up logs sh apps down clean

NETWORK := irsa-net
CLUSTER := irsa-local

.DEFAULT_GOAL := up

up:
	@docker network inspect $(NETWORK) >/dev/null 2>&1 || docker network create $(NETWORK)
	@rm -f .ready
	docker compose up -d --build
	@echo
	@echo "==> bootstrap is running inside the 'tools' container"
	@echo "    waiting for stack to be ready (3-5 min on first run; tail with: make logs)"
	@until [ -f .ready ]; do sleep 2; done
	@echo
	@cat .ready

logs:
	docker compose logs -f tools

sh:
	docker compose exec tools bash

apps:
	@for app in go node python; do \
		echo "==> building $$app"; \
		docker build -t irsa-$$app:dev application/$$app; \
		docker compose exec -T tools kind load docker-image irsa-$$app:dev --name $(CLUSTER); \
	done

down:
	-docker compose exec -T tools kind delete cluster --name $(CLUSTER) 2>/dev/null
	-docker rm -f $$(docker ps -aq -f label=io.x-k8s.kind.cluster=$(CLUSTER)) 2>/dev/null
	-docker compose down -v
	-docker network rm $(NETWORK) 2>/dev/null

clean: down
	rm -rf localstack/nginx/html .kubeconfig .ready
	rm -rf infrastructure/.terraform infrastructure/terraform.tfstate*
