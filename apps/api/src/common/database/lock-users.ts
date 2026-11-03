import type { EntityManager } from "typeorm";
import { UserEntity } from "../../auth/entities/user.entity";

/** Lock user rows in one global order before relationship-sensitive mutations. */
export async function lockUsers(
  manager: EntityManager,
  ...userIds: string[]
): Promise<void> {
  await lockUserRows(manager, "pessimistic_write", userIds);
}

/**
 * Shared (FOR SHARE) variant for high-volume participation such as voting: it still
 * waits for, and is waited on by, relationship changes that use `lockUsers` (blocks,
 * friendship), but concurrent participants no longer serialize behind one another.
 */
export async function shareLockUsers(
  manager: EntityManager,
  ...userIds: string[]
): Promise<void> {
  await lockUserRows(manager, "pessimistic_read", userIds);
}

async function lockUserRows(
  manager: EntityManager,
  mode: "pessimistic_write" | "pessimistic_read",
  userIds: string[],
): Promise<void> {
  const repository = manager.getRepository(UserEntity);
  for (const id of [...new Set(userIds)].sort()) {
    await repository
      .createQueryBuilder("u")
      .setLock(mode)
      .where("u.id = :id", { id })
      .getOneOrFail();
  }
}
