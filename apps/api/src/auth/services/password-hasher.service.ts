import { Injectable, type OnModuleInit } from "@nestjs/common";
import argon2 from "argon2";

const ARGON2_OPTIONS = {
  type: argon2.argon2id,
  memoryCost: 19_456,
  timeCost: 2,
  parallelism: 1,
  hashLength: 32,
} as const;

@Injectable()
export class PasswordHasherService implements OnModuleInit {
  private dummyHash = "";

  async onModuleInit(): Promise<void> {
    this.dummyHash = await this.hash("music-room-invalid-credential");
  }

  hash(password: string): Promise<string> {
    return argon2.hash(password, ARGON2_OPTIONS);
  }

  async verify(
    passwordHash: string | null,
    password: string,
  ): Promise<boolean> {
    const candidateHash = passwordHash ?? this.dummyHash;
    const matches = await argon2.verify(candidateHash, password);
    return passwordHash !== null && matches;
  }
}
