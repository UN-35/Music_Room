SHELL := /bin/sh
.DEFAULT_GOAL := help

COMPOSE := docker compose --env-file .env -f infra/compose.yaml
MOBILE_API_BASE_URL ?= http://10.0.2.2:3000
MOBILE_MODE ?= profile
MOBILE_WEB_API_BASE_URL ?= http://localhost:3000
MOBILE_WEB_PORT ?= 8080
FLUTTER ?= flutter
DART ?= dart
GOOGLE_SERVER_CLIENT_ID ?= $(shell sed -n 's/^GOOGLE_SERVER_CLIENT_ID=//p' .env 2>/dev/null | head -n 1)
ifeq ($(strip $(GOOGLE_SERVER_CLIENT_ID)),)
GOOGLE_SERVER_CLIENT_ID := $(shell sed -n 's/^GOOGLE_WEB_CLIENT_ID=//p' .env 2>/dev/null | head -n 1)
endif
MOBILE_GOOGLE_DEFINE = $(if $(strip $(GOOGLE_SERVER_CLIENT_ID)),--dart-define=GOOGLE_SERVER_CLIENT_ID=$(GOOGLE_SERVER_CLIENT_ID))
MOBILE_DEVICE ?= R83L402GRVM

.PHONY: help code setup bootstrap env install backend-install mobile-install \
	infra-up infra-down infra-logs backend-dev backend-test backend-lint \
	backend-typecheck backend-format-check backend-build backend-check \
	migration-run migration-revert migration-show migration-generate \
	openapi-generate openapi-check mobile-run mobile-phone-run mobile-web-run mobile-analyze mobile-test \
	mobile-format-check mobile-check mobile-linux-check vote-load vote-load-setup \
	playlist-load playlist-load-setup \
	control-load control-load-setup \
	capacity-setup capacity-load host-info resilience-check backup-restore-check \
	mobile-demo-setup mobile-integration mobile-live-integration \
	repository-check check

help: ## Show available commands.
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-24s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

code: ## Open this project in Visual Studio Code.
	code .

setup: env install ## Create local configuration and install all dependencies.

bootstrap: setup ## Alias for setup, matching the architecture documentation.

env: ## Create an ignored .env with generated local development secrets.
	@./scripts/setup-env.sh

install: backend-install mobile-install ## Install backend and mobile dependencies.

backend-install: ## Restore exact backend dependencies from package-lock.json.
	cd apps/api && npm ci

mobile-install: ## Restore mobile dependencies from pubspec.lock.
	@MUSIC_ROOM_FLUTTER_COMMAND="$(FLUTTER)" ./scripts/ensure-android-wrapper.sh
	cd apps/mobile && $(FLUTTER) pub get --enforce-lockfile

infra-up: ## Start PostgreSQL, Redis, and Mailpit.
	@test -f .env || (printf '%s\n' 'Run make env first.' && exit 1)
	$(COMPOSE) up -d --wait

infra-down: ## Stop local infrastructure without deleting its data.
	@test -f .env || (printf '%s\n' 'Run make env first.' && exit 1)
	$(COMPOSE) down

infra-logs: ## Follow local infrastructure logs.
	@test -f .env || (printf '%s\n' 'Run make env first.' && exit 1)
	$(COMPOSE) logs -f

backend-dev: ## Run the API in watch mode.
	cd apps/api && npm run start:dev

backend-test: ## Run backend unit and HTTP e2e tests.
	cd apps/api && npm test

backend-lint: ## Run backend ESLint checks.
	cd apps/api && npm run lint

backend-typecheck: ## Run strict backend TypeScript checks.
	cd apps/api && npm run typecheck

backend-format-check: ## Check backend formatting without modifying files.
	cd apps/api && npm run format:check

backend-build: ## Compile the backend.
	cd apps/api && npm run build

backend-check: backend-format-check backend-lint backend-typecheck backend-test backend-build openapi-check ## Validate the backend foundation.

migration-run: ## Apply pending TypeORM migrations.
	cd apps/api && npm run migration:run

migration-revert: ## Revert the latest applied TypeORM migration.
	cd apps/api && npm run migration:revert

migration-show: ## Show applied and pending TypeORM migrations.
	cd apps/api && npm run migration:show

migration-generate: ## Generate a migration; usage: make migration-generate NAME=DescriptiveName.
	@test -n "$(NAME)" || (printf '%s\n' 'NAME is required.' && exit 1)
	cd apps/api && npm run migration:generate -- src/infrastructure/database/migrations/$(NAME)

openapi-generate: ## Regenerate the committed OpenAPI contract.
	cd apps/api && npm run openapi:generate

openapi-check: ## Fail when the committed OpenAPI contract is stale.
	cd apps/api && npm run openapi:check

mobile-run: ## Run Flutter in profile mode; override with MOBILE_MODE=debug if needed.
	cd apps/mobile && $(FLUTTER) run --$(MOBILE_MODE) --dart-define=API_BASE_URL=$(MOBILE_API_BASE_URL) $(MOBILE_GOOGLE_DEFINE)

mobile-phone-run: ## Run a non-debug release build on the connected phone using the local API.
	adb -s $(MOBILE_DEVICE) reverse tcp:3000 tcp:3000
	cd apps/mobile && ORG_GRADLE_PROJECT_musicRoomLocalRelease=true $(FLUTTER) run --release -d $(MOBILE_DEVICE) --dart-define=API_BASE_URL=http://127.0.0.1:3000 $(MOBILE_GOOGLE_DEFINE)

mobile-web-run: ## Serve Flutter web on port 8080 in profile mode without opening a browser.
	cd apps/mobile && $(FLUTTER) run -d web-server --$(MOBILE_MODE) --web-hostname 127.0.0.1 --web-port $(MOBILE_WEB_PORT) --dart-define=API_BASE_URL=$(MOBILE_WEB_API_BASE_URL) $(MOBILE_GOOGLE_DEFINE)

mobile-analyze: ## Run strict Flutter static analysis.
	cd apps/mobile && $(FLUTTER) analyze

mobile-test: ## Run Flutter unit and widget tests.
	cd apps/mobile && $(FLUTTER) test

mobile-format-check: ## Check Dart formatting without modifying files.
	cd apps/mobile && $(DART) format --output=none --set-exit-if-changed lib test integration_test

mobile-check: mobile-format-check mobile-analyze mobile-test ## Validate the mobile application.

mobile-linux-check: ## Run pinned Flutter checks against Linux screenshot baselines.
	MUSIC_ROOM_FLUTTER_COMMAND="$(FLUTTER)" sh ./scripts/check-mobile-linux.sh

mobile-integration: ## Run the deterministic M10 Android UI/platform harness; pass DEVICE=<id>.
	@test -n "$(DEVICE)" || (printf '%s\n' 'DEVICE is required.' && exit 1)
	cd apps/mobile && $(FLUTTER) test integration_test/mobile_experience_test.dart -d $(DEVICE)

mobile-live-integration: ## Run real-stack M10 Android E2E; pass DEVICE=<id> after mobile-demo-setup.
	@test -n "$(DEVICE)" || (printf '%s\n' 'DEVICE is required.' && exit 1)
	@test -f /tmp/music-room-mobile-demo-defines.json || (printf '%s\n' 'Run make mobile-demo-setup first.' && exit 1)
	cd apps/mobile && $(FLUTTER) test integration_test/live_mobile_e2e_test.dart -d $(DEVICE) --dart-define=LIVE_E2E_REQUIRED=true --dart-define-from-file=/tmp/music-room-mobile-demo-defines.json

mobile-demo-setup: ## Prepare public-API-only evaluator accounts and DemoProvider data.
	node scripts/setup-mobile-demo.mjs

repository-check: ## Check tracked-file policy and whitespace.
	@./scripts/check-repository.sh

vote-load: ## Run the Track Vote k6 smoke with temporary supplied credentials.
	@test -n "$(ACCESS_TOKENS)" -a -n "$(EVENT_ID)" -a -n "$(TRACK_ID)" || (printf '%s\n' 'Set ACCESS_TOKENS, EVENT_ID, and TRACK_ID.' && exit 1)
	@command -v k6 >/dev/null || (printf '%s\n' 'k6 is not installed; see README for the Docker command.' && exit 1)
	k6 run load/vote-track-smoke.js

vote-load-setup: ## Create temporary verified users/event IDs under /tmp for vote-load.
	node scripts/setup-vote-load.mjs

playlist-load: ## Run the playlist conflict k6 smoke with temporary supplied credentials.
	@test -n "$(ACCESS_TOKENS)" -a -n "$(PLAYLIST_ID)" || (printf '%s\n' 'Set ACCESS_TOKENS and PLAYLIST_ID.' && exit 1)
	@command -v k6 >/dev/null || (printf '%s\n' 'k6 is not installed; see README for the Docker command.' && exit 1)
	k6 run load/playlist-conflict-smoke.js

playlist-load-setup: ## Create temporary verified users/playlist IDs under /tmp for playlist-load.
	node scripts/setup-playlist-load.mjs

control-load: ## Run the delegated control k6 smoke with temporary supplied actors.
	@test -n "$(CONTROL_ACTORS_JSON)" -a -n "$(UNAUTHORIZED_TOKEN)" || (printf '%s\n' 'Set CONTROL_ACTORS_JSON and UNAUTHORIZED_TOKEN.' && exit 1)
	@command -v k6 >/dev/null || (printf '%s\n' 'k6 is not installed; see README for setup.' && exit 1)
	k6 run load/control-command-smoke.js

control-load-setup: ## Create temporary verified users/devices/grants for control-load.
	node scripts/setup-control-load.mjs

CAPACITY_FIXTURE ?= /tmp/music-room-capacity.json
PROFILE ?= smoke
TARGET_VUS ?= 100

capacity-setup: ## Create CAPACITY_USERS verified users, friend pairs, devices, and shared rooms.
	CAPACITY_FIXTURE=$(CAPACITY_FIXTURE) node scripts/setup-capacity-load.mjs

capacity-load: ## Run the mixed three-service capacity test; PROFILE=smoke|step|sustained|spike|soak TARGET_VUS=n.
	@test -f $(CAPACITY_FIXTURE) || (printf '%s\n' 'Run make capacity-setup first.' && exit 1)
	@command -v k6 >/dev/null || (printf '%s\n' 'k6 is not installed; see docs/CAPACITY.md.' && exit 1)
	CAPACITY_FIXTURE=$(CAPACITY_FIXTURE) PROFILE=$(PROFILE) TARGET_VUS=$(TARGET_VUS) k6 run load/capacity-mixed.js

host-info: ## Print the host characteristics required next to a capacity claim.
	@sh scripts/capture-host.sh

resilience-check: ## Drill Redis/PostgreSQL outage and recovery; requires TOKEN=<access token>.
	sh scripts/resilience-check.sh

backup-restore-check: ## Dump PostgreSQL, restore into an isolated database, and verify it.
	sh scripts/backup-restore-check.sh

check: repository-check backend-check mobile-check ## Run all local foundation checks.
