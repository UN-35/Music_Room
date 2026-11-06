import 'dart:js_interop';
import 'dart:js_interop_unsafe';

Future<bool> launchSpotifyAuthorization(
  Future<Uri> Function() resolveUri,
) async {
  // Open the tab while the user's click still has browser activation. Waiting
  // for the API response first makes browsers block window.open as a popup.
  final popup = globalContext.callMethod<JSObject?>(
    'open'.toJS,
    'about:blank'.toJS,
    '_blank'.toJS,
  );
  if (popup == null) return false;

  try {
    final uri = await resolveUri();
    popup.setProperty('location'.toJS, uri.toString().toJS);
    return true;
  } on Object {
    popup.callMethod<JSAny?>('close'.toJS);
    rethrow;
  }
}
