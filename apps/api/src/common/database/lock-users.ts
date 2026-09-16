import type { EntityManager } from "typeorm";
import { UserEntity } from "../../auth/entities/user.entity";

/** Lock user rows in one global order before relationship-sensitive mutations. */
export async function lockUsers(
  manager: EntityManager,
  ...userIds: string[]
): Promise<void> {
  const repository = manager.getRepository(UserEntity);
  for (const id of [...new Set(userIds)].sort()) {
    await repository
      .createQueryBuilder("u")
      .setLock("pessimistic_write")
      .where("u.id = :id", { id })
      .getOneOrFail();
  }
}
