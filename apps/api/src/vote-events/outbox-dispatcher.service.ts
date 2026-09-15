import { Injectable, OnModuleDestroy, OnModuleInit } from "@nestjs/common";
import { DataSource } from "typeorm";
import { VoteOutboxEntity } from "./entities/vote-event.entity";
import { VoteEventsGateway } from "./vote-events.gateway";

const BATCH_SIZE = 50;
const POLL_MS = 1000;

@Injectable()
export class OutboxDispatcher implements OnModuleInit, OnModuleDestroy {
  private timer?: NodeJS.Timeout;
  private drainPromise: Promise<void> | undefined;

  constructor(
    private readonly dataSource: DataSource,
    private readonly gateway: VoteEventsGateway,
  ) {}

  onModuleInit(): void {
    this.timer = setInterval(() => void this.nudge(), POLL_MS);
    void this.nudge();
  }

  onModuleDestroy(): void {
    if (this.timer) clearInterval(this.timer);
  }

  nudge(): Promise<void> {
    if (!this.drainPromise) {
      this.drainPromise = this.drain().finally(() => {
        this.drainPromise = undefined;
      });
    }
    return this.drainPromise;
  }

  private async drain(): Promise<void> {
    for (let i = 0; i < BATCH_SIZE; i += 1) {
      const row = await this.dataSource.transaction(async (manager) => {
        const event = await manager
          .getRepository(VoteOutboxEntity)
          .createQueryBuilder("outbox")
          .where("outbox.published_at IS NULL")
          .orderBy("outbox.created_at", "ASC")
          .setLock("pessimistic_write")
          .setOnLocked("skip_locked")
          .getOne();
        if (!event) return undefined;
        const emitted = await this.gateway.emitCommitted(event);
        if (!emitted) return undefined;
        await manager
          .getRepository(VoteOutboxEntity)
          .update({ id: event.id }, { publishedAt: new Date() });
        return event.id;
      });
      if (!row) return;
    }
  }
}
