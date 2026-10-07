import { createHmac } from "node:crypto";

import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { InjectRepository } from "@nestjs/typeorm";
import type { EntityManager, Repository } from "typeorm";

import type { ClientMetadata } from "../common/request/client-metadata";
import { AuditLogEntity } from "./audit-log.entity";

export type AuditMetadata = Record<string, string | number | boolean | null>;
export interface StoredClientMetadata {
  installationId: string;
  platform: string;
  device: string;
  appVersion: string;
  requestId: string;
  ipHash: string;
}

@Injectable()
export class AuditService {
  private readonly ipHashKey: string;

  constructor(
    config: ConfigService,
    @InjectRepository(AuditLogEntity)
    private readonly auditRepository: Repository<AuditLogEntity>,
  ) {
    this.ipHashKey = config.getOrThrow<string>("FIELD_ENCRYPTION_KEY");
  }

  hashIp(ipAddress: string): string {
    return createHmac("sha256", this.ipHashKey).update(ipAddress).digest("hex");
  }

  async record(input: {
    actorUserId?: string | null;
    action: string;
    outcome: string;
    client: ClientMetadata;
    metadata?: AuditMetadata;
    manager?: EntityManager;
  }): Promise<void> {
    return this.recordStored({
      actorUserId: input.actorUserId ?? null,
      action: input.action,
      outcome: input.outcome,
      client: {
        installationId: input.client.installationId,
        platform: input.client.platform,
        device: input.client.device,
        appVersion: input.client.appVersion,
        requestId: input.client.requestId,
        ipHash: this.hashIp(input.client.ipAddress),
      },
      metadata: input.metadata ?? {},
      ...(input.manager ? { manager: input.manager } : {}),
    });
  }

  async recordStored(input: {
    actorUserId?: string | null;
    action: string;
    outcome: string;
    client: StoredClientMetadata;
    metadata?: AuditMetadata;
    manager?: EntityManager;
  }): Promise<void> {
    const repository = input.manager
      ? input.manager.getRepository(AuditLogEntity)
      : this.auditRepository;

    await repository.save(
      repository.create({
        actorUserId: input.actorUserId ?? null,
        ...input.client,
        action: input.action,
        outcome: input.outcome,
        metadata: input.metadata ?? {},
      }),
    );
  }
}
