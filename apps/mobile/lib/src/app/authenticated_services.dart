import '../auth/application/auth_controller.dart';
import '../auth/data/client_metadata.dart';
import '../auth/data/session_api.dart';
import '../auth/data/session_storage.dart';
import '../auth/domain/auth_models.dart';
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
    baseUrl = auth.baseUrl;
    _sessionVersion = auth.sessionVersion;
    social = SocialApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
    providers = ProviderApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
    voteEvents = VoteEventsApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
    playlists = PlaylistApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
    control = ControlApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
    sessions = SessionApi(
      baseUrl,
      this.metadata,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
      isSessionCurrent: () => _isCurrent,
    );
  }

  final AuthController auth;
  final ClientMetadataProvider metadata;
  late final Uri baseUrl;
  late final int _sessionVersion;

  late final SocialApi social;
  late final ProviderApi providers;
  late final VoteEventsApi voteEvents;
  late final PlaylistApi playlists;
  late final ControlApi control;
  late final SessionApi sessions;
  final List<void Function()> _realtimeDisposers = [];
  bool _disposed = false;

  bool get isDisposed => _disposed;

  bool get _isCurrent =>
      !_disposed &&
      auth.sessionVersion == _sessionVersion &&
      auth.baseUrl == baseUrl;

  void _requireCurrent() {
    if (!_isCurrent) {
      throw const ApiFailure(
        code: 'SESSION_CHANGED',
        message: 'Your session changed. Please try again.',
      );
    }
  }

  String? _readAccessToken() => _isCurrent ? auth.accessToken : null;

  Future<AuthTokens> _refreshSession() async {
    _requireCurrent();
    try {
      final tokens = await auth.refreshForAuthenticatedRequest();
      _requireCurrent();
      return tokens;
    } on Object {
      _requireCurrent();
      rethrow;
    }
  }

  Future<void> _invalidateSession() async {
    if (_isCurrent) await auth.invalidateFromTransport();
  }

  VoteEventsRealtime voteRealtime() {
    _requireCurrent();
    final realtime = VoteEventsRealtime(
      baseUrl: baseUrl,
      accessToken: _readAccessToken,
      refreshSession: () async {
        await _refreshSession();
      },
      invalidateSession: _invalidateSession,
    );
    _realtimeDisposers.add(realtime.dispose);
    return realtime;
  }

  PlaylistRealtime playlistRealtime() {
    _requireCurrent();
    final realtime = PlaylistRealtime(
      baseUrl: baseUrl,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
    );
    _realtimeDisposers.add(realtime.dispose);
    return realtime;
  }

  ControlRealtime controlRealtime() {
    _requireCurrent();
    final realtime = ControlRealtime(
      baseUrl: baseUrl,
      accessToken: _readAccessToken,
      refreshSession: _refreshSession,
      invalidateSession: _invalidateSession,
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
