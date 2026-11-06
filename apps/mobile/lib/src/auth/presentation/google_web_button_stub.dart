import 'package:flutter/material.dart';

import '../domain/auth_models.dart';

/// The native sign-in button is rendered by the authentication screen.
class GoogleWebAuthButton extends StatelessWidget {
  const GoogleWebAuthButton({required this.intent, this.onToken, super.key});
  final GoogleAuthIntent intent;
  final Future<bool> Function(String token)? onToken;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
