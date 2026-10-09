import { BadRequestException } from "@nestjs/common";
import type { ValidationError } from "class-validator";

import type { ApiFieldError } from "./api-exception.filter";

function flatten(errors: ValidationError[], parent = ""): ApiFieldError[] {
  return errors.flatMap((error) => {
    const field = parent ? `${parent}.${error.property}` : error.property;
    const own = Object.entries(error.constraints ?? {})
      .sort(([left], [right]) => left.localeCompare(right))
      .map(([code, message]) => ({ field, code, message }));
    return [...own, ...flatten(error.children ?? [], field)];
  });
}

export function validationException(
  errors: ValidationError[],
): BadRequestException {
  return new BadRequestException({
    code: "VALIDATION_FAILED",
    message: "Request validation failed.",
    fieldErrors: flatten(errors),
  });
}
