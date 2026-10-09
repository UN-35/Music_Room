import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { AUDIT_ACTIONS } from "../../src/audit/audit-actions";
import { AuditLogEntity } from "../../src/audit/audit-log.entity";
import { AuditRetentionService } from "../../src/audit/audit-retention.service";
import { AuditService } from "../../src/audit/audit.service";

describe("audit immutability and retention with PostgreSQL", () => {
  let app: INestApplication;
  let dataSource: DataSource;
  let audit: AuditService;
  let retention: AuditRetentionService;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = moduleRef.createNestApplication();
    await app.init();
    dataSource = app.get(DataSource);
    audit = app.get(AuditService);
    retention = app.get(AuditRetentionService);
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    await dataSource.query("TRUNCATE TABLE audit_logs RESTART IDENTITY");
  });

  it("allows insert but rejects application update and ordinary delete", async () => {
    await audit.recordStored({
      action: AUDIT_ACTIONS.AuthLogin,
      outcome: "success",
      client: {
        installationId: "integration-installation",
        platform: "android",
        device: "integration-device",
        appVersion: "0.1.0-test",
        requestId: "audit-immutability-test",
        ipHash: audit.hashIp("127.0.0.1"),
      },
      metadata: { userId: "safe-stable-id" },
    });
    const row = await dataSource.getRepository(AuditLogEntity).findOneByOrFail({
      requestId: "audit-immutability-test",
    });
    await expect(
      dataSource.getRepository(AuditLogEntity).update(row.id, {
        outcome: "failed",
      }),
    ).rejects.toThrow("audit records are immutable");
    await expect(
      dataSource.getRepository(AuditLogEntity).delete(row.id),
    ).rejects.toThrow("audit records may only be deleted by retention");
  });

  it("retention deletes only expired rows and appends operational evidence", async () => {
    const values = [
      ["old-request", "2025-01-01T00:00:00.000Z"],
      ["new-request", "2026-10-08T00:00:00.000Z"],
    ];
    for (const [requestId, createdAt] of values) {
      await dataSource.query(
        `INSERT INTO audit_logs
          (actor_user_id, installation_id, platform, device, app_version,
           request_id, ip_hash, action, outcome, metadata, created_at)
         VALUES (NULL, 'maintenance-test', 'server', 'test', 'test', $1,
           $2, $3, 'success', '{}'::jsonb, $4::timestamptz)`,
        [
          requestId,
          audit.hashIp("internal"),
          AUDIT_ACTIONS.AuthLogin,
          createdAt,
        ],
      );
    }

    await expect(
      retention.prune(new Date("2026-10-09T00:00:00.000Z")),
    ).resolves.toBe(1);
    const rows = await dataSource.getRepository(AuditLogEntity).find({
      order: { createdAt: "ASC" },
    });
    expect(rows.map((row) => row.requestId)).toEqual([
      "new-request",
      "retention-2026-10-09T00:00:00.000Z",
    ]);
    expect(rows.at(-1)).toMatchObject({
      action: AUDIT_ACTIONS.AuditRetention,
      metadata: {
        cutoff: "2025-10-09T00:00:00.000Z",
        deleted: 1,
      },
    });
  });
});
