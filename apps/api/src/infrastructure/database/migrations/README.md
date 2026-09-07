# Database migrations

TypeORM migrations are the only supported way to change the PostgreSQL schema.
Automatic schema synchronization is disabled in every environment.

Generate a migration after adding or changing entities:

```sh
npm run migration:generate -- src/infrastructure/database/migrations/DescriptiveName
```

Review generated SQL before committing it. Run and revert migrations through the root
Makefile. No domain schema exists in Milestone 2, so there is intentionally no empty
placeholder migration.
