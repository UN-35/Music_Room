export const GOOGLE_IDENTITY_VERIFIER = Symbol("GOOGLE_IDENTITY_VERIFIER");

export interface VerifiedGoogleIdentity {
  subject: string;
  email: string;
  emailVerified: boolean;
}

export interface GoogleIdentityVerifier {
  verify(idToken: string): Promise<VerifiedGoogleIdentity>;
}
