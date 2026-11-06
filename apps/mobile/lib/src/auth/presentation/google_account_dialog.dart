import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../ui/app_colors.dart';
import '../application/auth_controller.dart';
import '../domain/auth_models.dart';
import 'google_web_button.dart';

class GoogleAccountDialog extends StatefulWidget {
  const GoogleAccountDialog({
    required this.auth,
    required this.unlink,
    super.key,
  });

  final AuthController auth;
  final bool unlink;

  @override
  State<GoogleAccountDialog> createState() => _GoogleAccountDialogState();
}

class _GoogleAccountDialogState extends State<GoogleAccountDialog> {
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  bool _chooseGoogle = false;
  String? _error;

  bool get _canSubmit => !_busy && _password.text.trim().isNotEmpty;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<bool> _complete(Future<bool> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final success = await action();
    if (!mounted) return success;
    if (success) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _chooseGoogle = false;
        _error = widget.auth.error ?? 'That did not work. Please try again.';
      });
    }
    return success;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (kIsWeb && !widget.unlink) {
      FocusScope.of(context).unfocus();
      setState(() {
        _chooseGoogle = true;
        _error = null;
      });
      return;
    }
    await _complete(
      () => widget.unlink
          ? widget.auth.unlinkGoogle(_password.text)
          : widget.auth.linkGoogle(_password.text),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: AppColors.surface,
    insetPadding: const EdgeInsets.all(20),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Image.asset(
                  'assets/google_g.png',
                  width: 28,
                  height: 28,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.unlink ? 'Unlink Google' : 'Link Google',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _chooseGoogle
                  ? 'Choose the Google account you want to link.'
                  : widget.unlink
                  ? 'Confirm your current password to disconnect Google from your account.'
                  : 'Confirm your current password, then choose your Google account.',
              style: TextStyle(color: AppColors.textMuted, height: 1.5),
            ),
            const SizedBox(height: 24),
            if (_chooseGoogle)
              SizedBox(
                height: 48,
                child: GoogleWebAuthButton(
                  intent: GoogleAuthIntent.signIn,
                  onToken: (token) => _complete(
                    () =>
                        widget.auth.linkGoogleWithToken(_password.text, token),
                  ),
                ),
              )
            else ...[
              TextField(
                key: const Key('google-account-password'),
                controller: _password,
                autofocus: true,
                obscureText: _obscure,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Current password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Show password' : 'Hide password',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                key: const Key('google-account-continue'),
                onPressed: _canSubmit ? _submit : null,
                child: Text(
                  _busy
                      ? 'Please wait…'
                      : widget.unlink
                      ? 'Unlink'
                      : 'Continue',
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
