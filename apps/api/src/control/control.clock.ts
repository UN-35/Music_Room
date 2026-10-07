import { Injectable } from "@nestjs/common";

@Injectable()
export class ControlClock {
  now(): Date {
    return new Date();
  }
}
