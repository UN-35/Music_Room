import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { DataSource } from "typeorm";

import { AUDIT_ACTIONS } from "./audit-actions";
import { AuditLogEntity } from "./audit-log.entity";
import { AuditService } from "./audit.service";

@Injectable()
export class AuditRetentionService {
  private readonly retentionDays: number;

  constructor(
    config: ConfigService,
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
  ) {
    this.retentionDays = config.getOrThrow<number>("AUDIT_RETENTION_DAYS");
  }

  async prune(now = new Date()): Promise<number> {
    const cutoff = new Date(
      now.getTime() - this.retentionDays * 24 * 60 * 60 * 1_000,
    );
    return this.dataSource.transaction(async (manager) => {
      await manager.query(
        `SELECT set_config('music_room.audit_retention', 'enabled', true)`,
      );
      const result = await manager
        .getRepository(AuditLogEntity)
        .createQueryBuilder()
        .delete()
        .where("created_at < :cutoff", { cutoff })
        .execute();
      const deleted = result.affected ?? 0;
      await this.audit.recordStored({
        action: AUDIT_ACTIONS.AuditRetention,
        outcome: "success",
        client: {
          installationId: "maintenance",
          platform: "server",
          device: "audit-retention",
          appVersion: "server",
          requestId: `retention-${now.toISOString()}`,
          ipHash: this.audit.hashIp("internal"),
        },
        metadata: { cutoff: cutoff.toISOString(), deleted },
        manager,
      });
      return deleted;
    });
  }
}
