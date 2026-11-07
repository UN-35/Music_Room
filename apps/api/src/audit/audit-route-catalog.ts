import {
  AUDIT_ACTIONS,
  PLAYBACK_AUDIT_ACTIONS,
  type AuditAction,
} from "./audit-actions";

interface AuditedRoute {
  method: "POST" | "PATCH" | "DELETE";
  path: RegExp;
  action: AuditAction;
}

export const AUDITED_MUTATION_ROUTES: readonly AuditedRoute[] = [
  {
    method: "POST",
    path: /^\/v1\/providers\/spotify\/authorize$/,
    action: AUDIT_ACTIONS.ProviderConnect,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/register$/,
    action: AUDIT_ACTIONS.AuthRegister,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/email\/verify$/,
    action: AUDIT_ACTIONS.AuthEmailVerify,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/email\/resend-verification$/,
    action: AUDIT_ACTIONS.AuthVerificationResend,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/login$/,
    action: AUDIT_ACTIONS.AuthLogin,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/google$/,
    action: AUDIT_ACTIONS.AuthGoogleLogin,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/refresh$/,
    action: AUDIT_ACTIONS.AuthRefresh,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/password\/request-reset$/,
    action: AUDIT_ACTIONS.AuthPasswordResetRequest,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/password\/reset$/,
    action: AUDIT_ACTIONS.AuthPasswordResetComplete,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/logout$/,
    action: AUDIT_ACTIONS.AuthLogout,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/logout\/refresh$/,
    action: AUDIT_ACTIONS.AuthLogout,
  },
  {
    method: "DELETE",
    path: /^\/v1\/auth\/sessions\/[0-9a-f-]+$/i,
    action: AUDIT_ACTIONS.AuthSessionRevoke,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/sessions\/revoke-others$/,
    action: AUDIT_ACTIONS.AuthSessionsRevokeOthers,
  },
  {
    method: "POST",
    path: /^\/v1\/auth\/google\/link$/,
    action: AUDIT_ACTIONS.AuthGoogleLink,
  },
  {
    method: "DELETE",
    path: /^\/v1\/auth\/google\/link$/,
    action: AUDIT_ACTIONS.AuthGoogleUnlink,
  },
  {
    method: "PATCH",
    path: /^\/v1\/users\/me\/profile$/,
    action: AUDIT_ACTIONS.ProfileUpdate,
  },
  {
    method: "POST",
    path: /^\/v1\/friends\/requests\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.FriendRequest,
  },
  {
    method: "POST",
    path: /^\/v1\/friends\/requests\/[0-9a-f-]+\/accept$/,
    action: AUDIT_ACTIONS.FriendAccept,
  },
  {
    method: "POST",
    path: /^\/v1\/friends\/requests\/[0-9a-f-]+\/reject$/,
    action: AUDIT_ACTIONS.FriendReject,
  },
  {
    method: "DELETE",
    path: /^\/v1\/friends\/requests\/[0-9a-f-]+\/cancel$/,
    action: AUDIT_ACTIONS.FriendCancel,
  },
  {
    method: "DELETE",
    path: /^\/v1\/friends\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.FriendRemove,
  },
  {
    method: "POST",
    path: /^\/v1\/friends\/blocks\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.FriendBlock,
  },
  {
    method: "DELETE",
    path: /^\/v1\/friends\/blocks\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.FriendUnblock,
  },
  {
    method: "POST",
    path: /^\/v1\/preferences$/,
    action: AUDIT_ACTIONS.PreferenceAdd,
  },
  {
    method: "DELETE",
    path: /^\/v1\/preferences$/,
    action: AUDIT_ACTIONS.PreferenceRemove,
  },
  {
    method: "POST",
    path: /^\/v1\/providers\/connections$/,
    action: AUDIT_ACTIONS.ProviderConnect,
  },
  {
    method: "DELETE",
    path: /^\/v1\/providers\/connections\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.ProviderDisconnect,
  },
  {
    method: "POST",
    path: /^\/v1\/installations\/me$/,
    action: AUDIT_ACTIONS.InstallationRegister,
  },
  {
    method: "POST",
    path: /^\/v1\/providers\/connections\/[0-9a-f-]+\/devices\/sync$/,
    action: AUDIT_ACTIONS.PlaybackDeviceSync,
  },
  {
    method: "POST",
    path: /^\/v1\/playback-devices\/[0-9a-f-]+\/commands$/,
    action: AUDIT_ACTIONS.PlaybackPlay,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events$/,
    action: AUDIT_ACTIONS.VoteEventCreate,
  },
  {
    method: "PATCH",
    path: /^\/v1\/vote-events\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.VoteEventUpdate,
  },
  {
    method: "DELETE",
    path: /^\/v1\/vote-events\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.VoteEventDelete,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/invitations\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.VoteEventInvite,
  },
  {
    method: "DELETE",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/invitations\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.VoteEventInviteRemove,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/suggestions$/,
    action: AUDIT_ACTIONS.VoteEventSuggest,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/suggestions\/[0-9a-f-]+\/votes$/,
    action: AUDIT_ACTIONS.VoteEventVote,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/advance$/,
    action: AUDIT_ACTIONS.VoteEventAdvance,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/autoplay$/,
    action: AUDIT_ACTIONS.VoteEventAutoplay,
  },
  {
    method: "DELETE",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/autoplay$/,
    action: AUDIT_ACTIONS.VoteEventAutoplay,
  },
  {
    method: "POST",
    path: /^\/v1\/vote-events\/[0-9a-f-]+\/advances\/[0-9a-f-]+\/retry-playback$/,
    action: AUDIT_ACTIONS.VoteEventAdvance,
  },
  {
    method: "POST",
    path: /^\/v1\/playlists$/,
    action: AUDIT_ACTIONS.PlaylistCreate,
  },
  {
    method: "PATCH",
    path: /^\/v1\/playlists\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.PlaylistUpdate,
  },
  {
    method: "DELETE",
    path: /^\/v1\/playlists\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.PlaylistDelete,
  },
  {
    method: "POST",
    path: /^\/v1\/playlists\/[0-9a-f-]+\/invitations\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.PlaylistInvite,
  },
  {
    method: "DELETE",
    path: /^\/v1\/playlists\/[0-9a-f-]+\/invitations\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.PlaylistInviteRemove,
  },
  {
    method: "POST",
    path: /^\/v1\/playlists\/[0-9a-f-]+\/items$/,
    action: AUDIT_ACTIONS.PlaylistItemAdd,
  },
  {
    method: "DELETE",
    path: /^\/v1\/playlists\/[0-9a-f-]+\/items\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.PlaylistItemRemove,
  },
  {
    method: "POST",
    path: /^\/v1\/playlists\/[0-9a-f-]+\/items\/[0-9a-f-]+\/move$/,
    action: AUDIT_ACTIONS.PlaylistItemMove,
  },
  {
    method: "POST",
    path: /^\/v1\/control\/grants$/,
    action: AUDIT_ACTIONS.ControlGrantCreate,
  },
  {
    method: "PATCH",
    path: /^\/v1\/control\/grants\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.ControlGrantUpdate,
  },
  {
    method: "DELETE",
    path: /^\/v1\/control\/grants\/[0-9a-f-]+$/,
    action: AUDIT_ACTIONS.ControlGrantRevoke,
  },
  {
    method: "POST",
    path: /^\/v1\/control\/devices\/[0-9a-f-]+\/commands$/,
    action: AUDIT_ACTIONS.ControlCommandSubmit,
  },
  {
    method: "POST",
    path: /^\/v1\/telemetry\/events$/,
    action: AUDIT_ACTIONS.ClientTelemetry,
  },
];

/** Reads that are infrastructure probes rather than user actions. */
const UNAUDITED_READ_PREFIXES = ["/v1/health"] as const;

export function isAuditedRead(method: string, path: string): boolean {
  return (
    method === "GET" &&
    path.startsWith("/v1/") &&
    !UNAUDITED_READ_PREFIXES.some(
      (prefix) => path === prefix || path.startsWith(`${prefix}/`),
    )
  );
}

export function auditActionForRequest(
  method: string,
  path: string,
  body?: unknown,
): AuditAction | null {
  if (method === "POST" && path === "/v1/auth/google") {
    return hasStringProperty(body, "intent", "register")
      ? AUDIT_ACTIONS.AuthGoogleRegister
      : AUDIT_ACTIONS.AuthGoogleLogin;
  }
  if (
    method === "POST" &&
    /^\/v1\/playback-devices\/[0-9a-f-]+\/commands$/i.test(path) &&
    typeof body === "object" &&
    body !== null &&
    "action" in body &&
    typeof body.action === "string" &&
    body.action in PLAYBACK_AUDIT_ACTIONS
  ) {
    return PLAYBACK_AUDIT_ACTIONS[
      body.action as keyof typeof PLAYBACK_AUDIT_ACTIONS
    ];
  }
  const mutation = AUDITED_MUTATION_ROUTES.find(
    (route) => route.method === method && route.path.test(path),
  )?.action;
  if (mutation) return mutation;
  return isAuditedRead(method, path) ? AUDIT_ACTIONS.ApiRead : null;
}

function hasStringProperty(
  value: unknown,
  property: string,
  expected: string,
): boolean {
  return (
    typeof value === "object" &&
    value !== null &&
    property in value &&
    (value as Record<string, unknown>)[property] === expected
  );
}
