export type AuditMetadataValue =
  | string
  | number
  | boolean
  | null
  | AuditMetadataValue[]
  | { [key: string]: AuditMetadataValue };

export type AuditMetadata = Record<string, AuditMetadataValue>;

const SENSITIVE_KEY =
  /(password|token|secret|authorization|cookie|credential|apikey)/i;
const REDACTED = "[REDACTED]";

export function sanitizeAuditMetadata(
  metadata: AuditMetadata,
  rejectSensitive: boolean,
): AuditMetadata {
  return sanitizeObject(metadata, rejectSensitive, "metadata");
}

function sanitizeObject(
  value: Record<string, AuditMetadataValue>,
  rejectSensitive: boolean,
  path: string,
): AuditMetadata {
  const result: AuditMetadata = {};
  for (const [key, entry] of Object.entries(value)) {
    if (SENSITIVE_KEY.test(key.replace(/[-_]/g, ""))) {
      if (rejectSensitive) {
        throw new Error(
          `Sensitive audit metadata key rejected at ${path}.${key}`,
        );
      }
      result[key] = REDACTED;
      continue;
    }
    result[key] = sanitizeValue(entry, rejectSensitive, `${path}.${key}`);
  }
  return result;
}

function sanitizeValue(
  value: AuditMetadataValue,
  rejectSensitive: boolean,
  path: string,
): AuditMetadataValue {
  if (Array.isArray(value)) {
    return value.map((entry, index) =>
      sanitizeValue(entry, rejectSensitive, `${path}[${index}]`),
    );
  }
  if (value !== null && typeof value === "object") {
    return sanitizeObject(value, rejectSensitive, path);
  }
  return value;
}
