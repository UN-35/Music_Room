import 'package:url_launcher/url_launcher.dart';

Future<bool> launchSpotifyAuthorization(
  Future<Uri> Function() resolveUri,
) async {
  final uri = await resolveUri();
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
