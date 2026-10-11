import '../auth/application/auth_controller.dart';
import '../auth/data/client_metadata.dart';
import '../auth/data/session_api.dart';
import '../auth/data/session_storage.dart';
import '../control/control_api.dart';
import '../control/control_realtime.dart';
import '../playlists/playlist_api.dart';
import '../playlists/playlist_realtime.dart';
import '../providers/provider_api.dart';
import '../social/social_api.dart';
import '../vote_events/vote_events_api.dart';
import '../vote_events/vote_events_realtime.dart';

/// One authenticated feature composition for one app shell.
///
/// Session ownership remains in [AuthController]. Screens receive these clients rather
/// than constructing their own metadata, REST, refresh, and invalidation stacks.
class AuthenticatedServices {
  AuthenticatedServices(this.auth, {ClientMetadataProvider? metadata})
    : metadata =
          metadata ?? PlatformClientMetadataProvider(SecureSessionStorage()) {
    final baseUrl = auth.baseUrl;
    social = SocialApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    providers = ProviderApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    voteEvents = VoteEventsApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    playlists = PlaylistApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    control = ControlApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    sessions = SessionApi(
      baseUrl,
      this.metadata,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
  }

  final AuthController auth;
  final ClientMetadataProvider metadata;
  Uri get baseUrl => auth.baseUrl;

  late final SocialApi social;
  late final ProviderApi providers;
  late final VoteEventsApi voteEvents;
  late final PlaylistApi playlists;
  late final ControlApi control;
  late final SessionApi sessions;
  final List<void Function()> _realtimeDisposers = [];
  bool _disposed = false;

  bool get isDisposed => _disposed;

  VoteEventsRealtime voteRealtime() {
    final realtime = VoteEventsRealtime(
      baseUrl: baseUrl,
      accessToken: () => auth.accessToken,
      refreshSession: () async {
        await auth.refreshForAuthenticatedRequest();
      },
      invalidateSession: auth.invalidateFromTransport,
    );
    _realtimeDisposers.add(realtime.dispose);
    return realtime;
  }

  PlaylistRealtime playlistRealtime() {
    final realtime = PlaylistRealtime(
      baseUrl: baseUrl,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    _realtimeDisposers.add(realtime.dispose);
    return realtime;
  }

  ControlRealtime controlRealtime() {
    final realtime = ControlRealtime(
      baseUrl: baseUrl,
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    _realtimeDisposers.add(realtime.dispose);
    return realtime;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final dispose in _realtimeDisposers) {
      dispose();
    }
    _realtimeDisposers.clear();
  }
}
