import { Module } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { TypeOrmModule } from "@nestjs/typeorm";

import { createDatabaseOptions } from "./database.options";

@Module({
  imports: [
    TypeOrmModule.forRootAsync({
      inject: [ConfigService],
      useFactory: (config: ConfigService) => ({
        ...createDatabaseOptions(
          config.getOrThrow<string>("DATABASE_URL"),
          config.getOrThrow<boolean>("DATABASE_SSL"),
        ),
        autoLoadEntities: true,
      }),
    }),
  ],
})
export class DatabaseModule {}
