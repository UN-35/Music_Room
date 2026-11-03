# Backend dependency advisory review

Reviewed 2026-10-08 after hosted run `37772600094` stopped before integration tests.

The initial `npm audit --json` result was 41 advisories: 9 moderate, 31 high, and 1 critical. A non-forced `npm audit fix` safely updated lockfile-only patch releases first. The remaining high-severity paths were then addressed deliberately.

| Package | Severity | Relationship / use | Vulnerable path | Resolution | Compatibility |
| --- | --- | --- | --- | --- | --- |
| `proxy-addr` | critical | transitive runtime | `@nestjs/platform-express` -> `express` -> `proxy-addr` | 2.0.8 | patch; applied by normal audit fix |
| `nodemailer` | high | direct runtime | application email transport | 10.0.16 | patch within the existing major; direct exact pin updated |
| `multer` | moderate | transitive runtime | `@nestjs/platform-express` -> `multer` | 2.4.0 through `@nestjs/platform-express` 11.2.7 | Nest minor and Multer minor; obsolete override removed |
| `braces` | high | transitive development | Jest 29 -> `micromatch` -> `braces` | removed by Jest 30.5.2 | Jest tooling major required because no patched `braces` 3.x release exists; `ts-jest` 29.4.14 explicitly supports Jest 30 |
| `brace-expansion` | high/moderate | transitive runtime and development | TypeORM, Jest, Nest CLI, ESLint | 1.1.21, 2.1.7, and 5.0.12 as selected by each parent | compatible patches from normal audit fix |
| `fast-uri` | moderate | transitive development | Nest CLI -> Angular DevKit -> Ajv | 3.1.8 | patch from normal audit fix |
| `handlebars` | critical | transitive development | `ts-jest` -> `handlebars` | 4.7.10 | patch from normal audit fix after the advisory was published during the evidence pass |
| `js-yaml` | moderate | transitive runtime and development | Nest Swagger 11.4.7; Jest coverage tooling | remains at parent-pinned 5.3.0 and 3.15.2 | npm proposes Nest Swagger 12 for the runtime path; no compatible 3.x fix exists for the coverage path |
| `sprintf-js` | moderate | transitive development | Jest coverage tooling -> `js-yaml` 3 -> `argparse` | remains at 1.0.3 | no compatible parent update is available |

After remediation, `npm audit --audit-level=high` exits successfully with zero high or critical advisories. The remaining 21 findings are moderate. The runtime `js-yaml` finding is constrained by Nest Swagger's exact dependency and npm proposes a framework-major upgrade; the remaining findings are development-only coverage-tool paths. No audit exception, omitted dependency class, lowered threshold, or forced audit upgrade is used. The safe Handlebars update also selected `babel-plugin-istanbul` 8.0.2 through its existing compatible range.

Milestone 9 Pass A adds direct runtime dependency `helmet` 8.1.0 for maintained HTTP
security-header behavior. It introduces no high/critical advisory and is covered by the
same lockfile audit gate; CSP/HSTS/frame/referrer/nosniff behavior is configured and
tested rather than relying on defaults blindly.

## Local release-gate refresh — 2026-10-25

The restored lockfile reported 7 findings (3 high and 4 moderate). Compatible updates
now select `body-parser` 2.4.0, `fast-uri` 3.1.9, `qs` 6.16.1, and direct dependency
`nodemailer` 10.2.1. Nest's current platform adapter pins vulnerable `multer` 2.4.0,
so a scoped `@nestjs/platform-express` override selects the patched 2.5.0 release.
Remove that override once the adapter itself depends on a patched version. No
framework downgrade, forced audit fix, or lowered audit threshold was used.

`npm audit --audit-level=high` now passes with zero high/critical findings. Two
moderate findings remain: `js-yaml` and its parent `@nestjs/swagger`. The registry
proposes Swagger 12 as the automatic fix; this refresh retains Swagger 11 rather
than combining a framework-major migration with the security patch set. These are
current local audit results, not evidence of a new hosted CI run.
