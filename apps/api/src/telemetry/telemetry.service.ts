import { Injectable } from "@nestjs/common";
import { DataSource } from "typeorm";

import { CLIENT_TELEMETRY_AUDIT_ACTIONS } from "../audit/audit-actions";
import { AuditService } from "../audit/audit.service";
import type { ClientMetadata } from "../common/request/client-metadata";
import type { TelemetryEventDto } from "./telemetry.dto";

@Injectable()
export class TelemetryService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
  ) {}

  /** Stores one audit row per client action; a batch is stored all-or-nothing. */
  async record(
    actorUserId: string | null,
    events: readonly TelemetryEventDto[],
    client: ClientMetadata,
  ): Promise<number> {
    await this.dataSource.transaction(async (manager) => {
      for (const event of events) {
        await this.audit.record({
          actorUserId,
          action: CLIENT_TELEMETRY_AUDIT_ACTIONS[event.type],
          outcome: "success",
          client,
          metadata: { name: event.name, occurredAt: event.occurredAt },
          manager,
        });
      }
    });
    return events.length;
  }
}
