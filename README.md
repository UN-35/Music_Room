# Music Room

Music Room is an Android-first, connected, collaborative music application for the 42
curriculum. The planned product implements Music Track Vote, Music Playlist Editor, and
Music Control Delegation.

**Current status:** Milestone 2 provides the reproducible technical foundation only.
There is no authentication or Music Room domain functionality yet.

## Foundation stack

- Flutter 3.47.2 / Dart 3.13.2, Android target
- Node.js 24, NestJS 11, strict TypeScript, npm lockfile
- TypeORM 0.3 with explicit PostgreSQL migrations and synchronization disabled
- PostgreSQL 17.11, Redis 7.4.9, and Mailpit 1.30.0 through Docker Compose
- REST/JSON with committed OpenAPI and Swagger UI
- GitHub Actions for repository, backend, and Flutter Android validation

PostgreSQL is the required authoritative store. Redis is non-authoritative and may only
support ephemeral coordination, limits, and later WebSocket fan-out. If Redis is down,
readiness reports degradation; PostgreSQL loss makes readiness fail.

## Prerequisites

- Node.js 22-24 and npm
- Flutter 3.47.2 or a compatible stable release, including Android tooling
- Docker with the Compose plugin
- Make and OpenSSL

No third-party library source is committed. `npm ci` and `flutter pub get` restore the
locked dependencies after a clone.

## First setup

```sh
make setup
make infra-up
make migration-run
make backend-dev
```

`make setup` creates an ignored `.env` with random local development secrets and
installs both lockfiles. It never overwrites an existing `.env`.

Once the API starts:

- Liveness: `http://localhost:3000/v1/health`
- Dependency readiness: `http://localhost:3000/v1/health/ready`
- Swagger UI: `http://localhost:3000/docs/`
- OpenAPI JSON: `http://localhost:3000/openapi.json`

Mailpit receives local SMTP on port `1025`; its browser UI is
`http://localhost:8025`.

## Mobile health check

Start an Android emulator, then run:

```sh
make mobile-run
```

The emulator default is `http://10.0.2.2:3000`. Override it when needed:

```sh
make mobile-run MOBILE_API_BASE_URL=http://host:port
```

The health screen also accepts a URL at runtime. This directly proves the subject's
requirement that the backend address be configurable for testing. Cleartext HTTP is
allowed only in the Android debug manifest; deployed environments must use HTTPS.

## Common commands

| Command | Purpose |
|---|---|
| `make help` | List supported commands. |
| `make setup` / `make bootstrap` | Create local configuration and restore dependencies. |
| `make infra-up` / `make infra-down` | Start or stop PostgreSQL, Redis, and Mailpit. |
| `make backend-dev` | Run the API in watch mode. |
| `make backend-check` | Format-check, lint, typecheck, test, build, and verify OpenAPI. |
| `make migration-run` | Apply pending TypeORM migrations. |
| `make migration-generate NAME=Name` | Generate a reviewed schema migration. |
| `make openapi-generate` | Regenerate `openapi/music-room.yaml`. |
| `make mobile-check` | Format-check, analyze, and test Flutter. |
| `make check` | Run every local foundation check. |

Docker execution is intentionally limited to infrastructure. Flutter development runs
on the host so emulators, devices, and hot reload work normally.

## Important structure

```text
apps/api/                  NestJS modular monolith foundation
apps/mobile/               Flutter Android application shell
infra/compose.yaml         PostgreSQL, Redis, and Mailpit
openapi/music-room.yaml    Generated API contract
scripts/                   Environment and repository checks
docs/                      Requirements, architecture, roadmap, ADRs
```

## Project documents

- [Requirements and traceability](docs/REQUIREMENTS.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Incremental roadmap](docs/ROADMAP.md)
- [Architecture decisions](docs/DECISIONS.md)

Secrets belong only in ignored `.env` files or the deployment secret store. Commit
`.env.example` keys and safe defaults, never real credentials or generated secrets.
