import 'spotify_auth_launcher_stub.dart'
    if (dart.library.js_interop) 'spotify_auth_launcher_web.dart'
    as platform;

Future<bool> launchSpotifyAuthorization(Future<Uri> Function() resolveUri) =>
    platform.launchSpotifyAuthorization(resolveUri);
