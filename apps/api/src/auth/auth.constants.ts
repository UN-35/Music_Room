export enum AccountStatus {
  Active = "active",
  Disabled = "disabled",
}

export enum ExternalIdentityProvider {
  Google = "google",
}

export enum RefreshTokenStatus {
  Active = "active",
  Rotated = "rotated",
  Revoked = "revoked",
}

export const ACCESS_TOKEN_TYPE = "access";
export const ACCESS_TOKEN_ISSUER = "music-room-api";
export const ACCESS_TOKEN_AUDIENCE = "music-room-mobile";
