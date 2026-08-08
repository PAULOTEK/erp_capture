COMPOSE ?= docker compose
RUN     := $(COMPOSE) run --rm pipeline

.PHONY: help up down build migrate seed pipeline transform export status logs test lint typecheck check

help:
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

up: ## sobe o MariaDB e constrói a imagem do pipeline
	$(COMPOSE) up -d --build mariadb
	$(COMPOSE) build pipeline

down: ## derruba a stack (mantém o volume de dados)
	$(COMPOSE) down

build: ## constrói a imagem do pipeline
	$(COMPOSE) build pipeline

migrate: ## aplica os DDLs (schemas, OLTP, bronze, silver, gold, views)
	$(RUN) migrate

seed: ## popula o OLTP com dados sintéticos (dev)
	$(RUN) seed --dias 30

pipeline: ## captura OLTP -> bronze
	$(RUN) capture

transform: ## bronze -> silver -> gold
	$(RUN) transform

export: ## gera XLSX + CSVs em ./exports
	$(RUN) export --dias 30

status: ## watermarks e últimas execuções
	$(RUN) status

logs: ## logs do MariaDB
	$(COMPOSE) logs -f mariadb

test: ## testes unitários
	pytest -q

lint: ## ruff
	ruff check src tests
	ruff format --check src tests

typecheck: ## mypy
	mypy

check: lint typecheck test ## lint + typecheck + testes
