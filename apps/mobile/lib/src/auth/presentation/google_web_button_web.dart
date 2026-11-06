import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

import '../../ui/music_room_ui.dart';
import '../application/auth_providers.dart';
import '../domain/auth_models.dart';

class GoogleWebAuthButton extends ConsumerStatefulWidget {
  const GoogleWebAuthButton({required this.intent, this.onToken, super.key});
  final GoogleAuthIntent intent;
  final Future<bool> Function(String token)? onToken;

  @override
  ConsumerState<GoogleWebAuthButton> createState() =>
      _GoogleWebAuthButtonState();
}

class _GoogleWebAuthButtonState extends ConsumerState<GoogleWebAuthButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _events;
  bool _ready = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await ref.read(authControllerProvider).initializeGoogleSignIn();
      if (!mounted) return;
      _events = GoogleSignIn.instance.authenticationEvents.listen(
        _onAuthentication,
        onError: (Object error) {
          if (mounted) setState(() => _error = safeFailureMessage(error));
        },
      );
      setState(() => _ready = true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = safeFailureMessage(error));
    }
  }

  Future<void> _onAuthentication(GoogleSignInAuthenticationEvent event) async {
    if (event is! GoogleSignInAuthenticationEventSignIn || _submitting) return;
    final token = event.user.authentication.idToken;
    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() => _error = 'Google did not return an identity token.');
      }
      return;
    }
    _submitting = true;
    try {
      final success = widget.onToken == null
          ? await ref
                .read(authControllerProvider)
                .googleAuthenticateWithToken(widget.intent, token)
          : await widget.onToken!(token);
      if (success &&
          widget.onToken == null &&
          mounted &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      _submitting = false;
    }
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Text(
        _error!,
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    if (!_ready) {
      return const SizedBox(
        height: 44,
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        child: web.renderButton(
          configuration: web.GSIButtonConfiguration(
            theme: web.GSIButtonTheme.filledBlack,
            size: web.GSIButtonSize.large,
            text: web.GSIButtonText.continueWith,
            shape: web.GSIButtonShape.rectangular,
            locale: 'en',
            minimumWidth: constraints.maxWidth.clamp(1.0, 400.0),
          ),
        ),
      ),
    );
  }
}
