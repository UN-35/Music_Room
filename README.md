# Music Room

Music Room is a planned mobile, connected, collaborative music application for the
42 curriculum. The project will implement all three subject services:

- Music Track Vote
- Music Playlist Editor
- Music Control Delegation

The repository is currently at **Milestone 1: requirements and architecture**. No
application implementation has started.

## Project documents

- [Requirements and traceability](docs/REQUIREMENTS.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Incremental roadmap](docs/ROADMAP.md)
- [Architecture decisions](docs/DECISIONS.md)

## Planned stack

- Flutter mobile application, with Android as the mandatory target
- NestJS modular-monolith backend using TypeScript
- PostgreSQL as the authoritative data store
- Redis for non-authoritative rate-limit, WebSocket, and coordination state
- REST/JSON API documented with OpenAPI, plus Socket.IO live updates
- Docker Compose and Make targets for reproducible local development

Dependencies will be restored from lockfiles; third-party libraries, generated
build outputs, and credentials will not be committed.
