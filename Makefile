SHELL := /bin/sh
.DEFAULT_GOAL := help

COMPOSE := docker compose --env-file .env -f infra/compose.yaml
FLUTTER ?= flutter
# Android emulator reaches the host's API at 10.0.2.2.
MOBILE_API_BASE_URL ?= http://10.0.2.2:3000
MOBILE_WEB_API_BASE_URL ?= http://localhost:3000
MOBILE_WEB_PORT ?= 8080
GOOGLE_SERVER_CLIENT_ID ?= $(shell sed -n 's/^GOOGLE_WEB_CLIENT_ID=//p' .env 2>/dev/null | head -n 1)
MOBILE_DEFINES = --dart-define=GOOGLE_SERVER_CLIENT_ID=$(GOOGLE_SERVER_CLIENT_ID)

.PHONY: help setup up down migrate api mobile web code

help: ## Show available commands.
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-10s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

setup: ## Create .env (first time only) and install dependencies.
	@./scripts/setup-env.sh
	cd apps/api && npm ci
	@MUSIC_ROOM_FLUTTER_COMMAND="$(FLUTTER)" ./scripts/ensure-android-wrapper.sh
	cd apps/mobile && $(FLUTTER) pub get

up: ## Start PostgreSQL, Redis, and Mailpit (Docker).
	$(COMPOSE) up -d --wait

down: ## Stop PostgreSQL, Redis, and Mailpit.
	$(COMPOSE) down

migrate: ## Create or update the database schema.
	cd apps/api && npm run migration:run

api: ## Run the API on http://localhost:3000 (Swagger at /docs).
	cd apps/api && npm run start:dev

mobile: ## Run the app on an Android emulator or phone.
	cd apps/mobile && $(FLUTTER) run --dart-define=API_BASE_URL=$(MOBILE_API_BASE_URL) $(MOBILE_DEFINES)

web: ## Serve the app in a browser on http://localhost:8080.
	cd apps/mobile && $(FLUTTER) run -d web-server --web-hostname 127.0.0.1 --web-port $(MOBILE_WEB_PORT) --dart-define=API_BASE_URL=$(MOBILE_WEB_API_BASE_URL) $(MOBILE_DEFINES)

code: ## Open the project in Visual Studio Code.
	code .
