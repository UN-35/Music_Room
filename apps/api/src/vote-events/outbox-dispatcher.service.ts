import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from "@nestjs/common";
import { DataSource, In } from "typeorm";
import { VoteOutboxEntity } from "./entities/vote-event.entity";
import { VoteEventsGateway } from "./vote-events.gateway";

const BATCH_SIZE = 50;
const POLL_MS = 1000;

@Injectable()
export class OutboxDispatcher implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(OutboxDispatcher.name);
  private timer: NodeJS.Timeout | undefined;
  private batchPromise: Promise<boolean> | undefined;
  private pumping = false;

  constructor(
    private readonly dataSource: DataSource,
    private readonly gateway: VoteEventsGateway,
  ) {}

  onModuleInit(): void {
    this.timer = setInterval(() => this.pumpInBackground(), POLL_MS);
    this.pumpInBackground();
  }

  async onModuleDestroy(): Promise<void> {
    if (this.timer) clearInterval(this.timer);
    this.timer = undefined;
    await this.batchPromise?.catch((error: unknown) => {
      this.logger.error(
        "Outbox drain failed during shutdown.",
        error instanceof Error ? error.stack : String(error),
      );
    });
  }

  /**
   * Called after a committed write: delivers at most one batch before the request
   * responds, then hands any remaining backlog to the background pump, so request
   * latency never depends on backlog size.
   */
  async nudge(): Promise<void> {
    if (await this.runBatch()) this.pumpInBackground();
  }

  /** One batch at a time per process; concurrent callers share the in-flight batch. */
  private runBatch(): Promise<boolean> {
    if (!this.batchPromise) {
      this.batchPromise = this.drainBatch().finally(() => {
        this.batchPromise = undefined;
      });
    }
    return this.batchPromise;
  }

  private pumpInBackground(): void {
    if (this.pumping || !this.timer) return;
    this.pumping = true;
    void (async (): Promise<void> => {
      try {
        while (this.timer && (await this.runBatch())) {
          // Keep draining full batches until the backlog is clear.
        }
      } catch (error: unknown) {
        this.logger.error(
          "Outbox drain failed; committed events remain pending for retry.",
          error instanceof Error ? error.stack : String(error),
        );
      } finally {
        this.pumping = false;
      }
    })();
  }

  /**
   * Claims up to BATCH_SIZE pending rows per transaction (SKIP LOCKED, so several API
   * instances can drain concurrently), emits them in commit order, and marks the
   * emitted prefix as published in one statement. Delivery stays at-least-once: a
   * crash mid-batch can only re-emit rows, and clients treat events as refetch hints.
   * Returns true when a full batch was delivered, meaning more may be pending.
   */
  private async drainBatch(): Promise<boolean> {
    const claimed = await this.dataSource.transaction(async (manager) => {
      const repository = manager.getRepository(VoteOutboxEntity);
      const events = await repository
        .createQueryBuilder("outbox")
        .where("outbox.published_at IS NULL")
        .orderBy("outbox.created_at", "ASC")
        .addOrderBy("outbox.id", "ASC")
        .limit(BATCH_SIZE)
        .setLock("pessimistic_write")
        .setOnLocked("skip_locked")
        .getMany();
      const published: string[] = [];
      for (const event of events) {
        if (!(await this.gateway.emitCommitted(event))) break;
        published.push(event.id);
      }
      if (published.length > 0) {
        await repository.update(
          { id: In(published) },
          { publishedAt: new Date() },
        );
      }
      return { found: events.length, published: published.length };
    });
    return claimed.found === BATCH_SIZE && claimed.published === claimed.found;
  }
}
