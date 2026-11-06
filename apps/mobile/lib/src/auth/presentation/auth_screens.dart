import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/authenticated_scaffold.dart';
import '../../app/authenticated_shell.dart';
import '../../config/api_config.dart';
import '../../config/app_flags.dart';
import '../../control/control_api.dart';
import '../../control/control_realtime.dart';
import '../../control/control_screen.dart';
import '../../health/health_client.dart';
import '../../playlists/playlist_api.dart';
import '../../playlists/playlist_realtime.dart';
import '../../playlists/playlist_screen.dart';
import '../../providers/provider_api.dart';
import '../../providers/provider_screen.dart';
import '../../social/social_api.dart';
import '../../social/social_screen.dart';
import '../../ui/app_colors.dart';
import '../../ui/music_room_logo.dart';
import '../../ui/music_room_ui.dart';
import '../../vote_events/vote_events_api.dart';
import '../../vote_events/vote_events_realtime.dart';
import '../../vote_events/vote_events_screen.dart';
import '../application/auth_controller.dart';
import '../application/auth_providers.dart';
import '../data/client_metadata.dart';
import '../data/session_api.dart';
import '../data/session_storage.dart';
import '../domain/auth_models.dart';
import '../domain/auth_validation.dart';
import 'google_web_button.dart';
import 'sessions_screen.dart';
import 'welcome_screen.dart';

class AuthRoot extends ConsumerStatefulWidget {
  const AuthRoot({this.showWelcome = true, this.metadata, super.key});

  final bool showWelcome;
  final ClientMetadataProvider? metadata;

  @override
  ConsumerState<AuthRoot> createState() => _AuthRootState();
}

class _AuthRootState extends ConsumerState<AuthRoot> {
  bool _welcomeDismissed = false;
  bool _hasBeenAuthenticated = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (auth.phase == AuthPhase.authenticated) _hasBeenAuthenticated = true;
    return switch (auth.phase) {
      AuthPhase.restoring => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthPhase.signedOut =>
        widget.showWelcome && !_welcomeDismissed && !_hasBeenAuthenticated
            ? WelcomeScreen(
                onSignIn: () => setState(() => _welcomeDismissed = true),
              )
            : const SignInScreen(),
      AuthPhase.verificationRequired => const VerificationScreen(),
      AuthPhase.authenticated => AuthenticatedShell(
        key: ValueKey('${auth.baseUrl}:${auth.user?.id}'),
        metadata: widget.metadata,
      ),
    };
  }
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    _email.addListener(_onChanged);
    _password.addListener(_onChanged);
  }

  @override
  void dispose() {
    _email.removeListener(_onChanged);
    _password.removeListener(_onChanged);
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _canSubmit =>
      AuthValidation.isValidEmail(_email.text) &&
      AuthValidation.isValidPassword(_password.text);

  Future<void> _submit() async {
    if (!_canSubmit) return;
    await ref
        .read(authControllerProvider)
        .login(_email.text.trim(), _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      key: const Key('sign-in-screen'),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          children: [
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.lg,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const MusicRoomLogo(),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Music Room',
                                      style: textTheme.headlineMedium?.copyWith(
                                        fontSize: 34,
                                        letterSpacing: -0.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'Pick the music together, wherever you are.',
                                style: textTheme.bodyLarge?.copyWith(
                                  color: AppColors.textMuted,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(
                                height: AppSpacing.xl + AppSpacing.sm,
                              ),
                              _EmailField(controller: _email),
                              const SizedBox(height: AppSpacing.md),
                              _PasswordField(
                                controller: _password,
                                label: 'Password',
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              FilledButton(
                                key: const Key('login-submit'),
                                onPressed: auth.busy || !_canSubmit
                                    ? null
                                    : _submit,
                                child: const Text('Sign in'),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              TextButton(
                                key: const Key('forgot-password-button'),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.accent,
                                  minimumSize: Size.zero,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.sm,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: auth.busy
                                    ? null
                                    : () => _open(
                                        context,
                                        'password_reset',
                                        const PasswordResetScreen(),
                                      ),
                                child: const Text('Forgot your password?'),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              const _OrDivider(),
                              const SizedBox(height: AppSpacing.md),
                              _GoogleAuthButton(
                                intent: GoogleAuthIntent.signIn,
                                buttonKey: const Key('google-sign-in-button'),
                                onPressed:
                                    auth.busy || !auth.googleSignInAvailable
                                    ? null
                                    : () => auth.googleAuthenticate(
                                        GoogleAuthIntent.signIn,
                                      ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: AppSpacing.sm,
                                children: [
                                  Text(
                                    'New here?',
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                  TextButton(
                                    key: const Key('register-button'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.accent,
                                      minimumSize: const Size(0, 40),
                                      padding: EdgeInsets.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: auth.busy
                                        ? null
                                        : () => _open(
                                            context,
                                            'register',
                                            const RegisterScreen(),
                                          ),
                                    child: const Text('Create an account'),
                                  ),
                                ],
                              ),
                              _Feedback(auth: auth),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (AppFlags.showDevTools)
              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  child: IconButton(
                    tooltip: 'Backend settings',
                    onPressed: () => _open(
                      context,
                      'backend_settings',
                      const BackendSettingsScreen(),
                    ),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider(height: 1, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Text(
            'or',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textMuted),
          ),
        ),
        const Expanded(child: Divider(height: 1, thickness: 1)),
      ],
    );
  }
}

class _GoogleAuthButton extends StatelessWidget {
  const _GoogleAuthButton({
    required this.buttonKey,
    required this.onPressed,
    required this.intent,
  });

  final Key buttonKey;
  final VoidCallback? onPressed;
  final GoogleAuthIntent intent;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: buttonKey,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
      ),
      onPressed: onPressed == null
          ? null
          : kIsWeb
          ? () => showDialog<void>(
              context: context,
              builder: (context) => Dialog(
                backgroundColor: AppColors.surface,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: 400,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Expanded(child: Text('Continue with Google')),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 44,
                          child: GoogleWebAuthButton(intent: intent),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : onPressed,
      icon: Image.asset(
        'assets/google_g.png',
        width: 20,
        height: 20,
        filterQuality: FilterQuality.high,
        excludeFromSemantics: true,
      ),
      label: const Text('Continue with Google'),
    );
  }
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    _email.addListener(_onChanged);
    _password.addListener(_onChanged);
  }

  @override
  void dispose() {
    _email.removeListener(_onChanged);
    _password.removeListener(_onChanged);
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _canSubmit =>
      AuthValidation.isValidEmail(_email.text) &&
      AuthValidation.isValidPassword(_password.text);

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final succeeded = await ref
        .read(authControllerProvider)
        .register(_email.text.trim(), _password.text);
    if (succeeded && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return _AuthFormScaffold(
      title: 'Create account',
      auth: auth,
      children: [
        _EmailField(controller: _email),
        const SizedBox(height: 16),
        _PasswordField(controller: _password, label: 'Password'),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('register-submit'),
          onPressed: auth.busy || !_canSubmit ? null : _submit,
          child: const Text('Create account'),
        ),
        const SizedBox(height: AppSpacing.md),
        const _OrDivider(),
        const SizedBox(height: AppSpacing.md),
        _GoogleAuthButton(
          intent: GoogleAuthIntent.register,
          buttonKey: const Key('google-register-button'),
          onPressed: auth.busy || !auth.googleSignInAvailable
              ? null
              : () => auth.googleAuthenticate(GoogleAuthIntent.register),
        ),
      ],
    );
  }
}

class VerificationScreen extends ConsumerStatefulWidget {
  const VerificationScreen({super.key});

  @override
  ConsumerState<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends ConsumerState<VerificationScreen> {
  final _token = TextEditingController();

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return Scaffold(
      appBar: _appBar(context),
      body: _PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.mark_email_unread_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Verify your email',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              auth.pendingEmail ?? 'Check your inbox for a verification link.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TextField(
              key: const Key('verification-token'),
              controller: _token,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Verification token',
                prefixIcon: Icon(Icons.key_outlined),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: auth.busy
                  ? null
                  : () => ref
                        .read(authControllerProvider)
                        .verifyEmail(_token.text),
              child: const Text('Verify email'),
            ),
            const SizedBox(height: AppSpacing.sm),
            FilledButton(
              key: const Key('resend-verification'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.textPrimary,
              ),
              onPressed: auth.busy
                  ? null
                  : ref.read(authControllerProvider).resendVerification,
              child: const Text('Resend email'),
            ),
            TextButton(
              onPressed: auth.busy ? null : auth.cancelVerification,
              child: const Text('Back to sign in'),
            ),
            _Feedback(auth: auth),
          ],
        ),
      ),
    );
  }
}

class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({super.key});

  @override
  ConsumerState<PasswordResetScreen> createState() =>
      _PasswordResetScreenState();
}

class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _email = TextEditingController();
  final _token = TextEditingController();
  final _password = TextEditingController();
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _email.addListener(_onChanged);
    _token.addListener(_onChanged);
    _password.addListener(_onChanged);
  }

  @override
  void dispose() {
    _email.removeListener(_onChanged);
    _token.removeListener(_onChanged);
    _password.removeListener(_onChanged);
    _email.dispose();
    _token.dispose();
    _password.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  bool get _canRequestReset => AuthValidation.isValidEmail(_email.text);

  bool get _canCompleteReset =>
      AuthValidation.isValidToken(_token.text) &&
      AuthValidation.isValidPassword(_password.text);

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return _AuthFormScaffold(
      title: 'Reset password',
      auth: auth,
      children: [
        _EmailField(controller: _email),
        const SizedBox(height: 16),
        OutlinedButton(
          key: const Key('request-reset'),
          onPressed: auth.busy || !_canRequestReset
              ? null
              : () async {
                  final ok = await auth.requestPasswordReset(
                    _email.text.trim(),
                  );
                  if (ok && mounted) setState(() => _requested = true);
                },
          child: const Text('Send reset email'),
        ),
        if (_requested) ...[
          const SizedBox(height: 24),
          TextField(
            key: const Key('reset-token'),
            controller: _token,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Reset token',
              prefixIcon: Icon(Icons.key_outlined),
            ),
          ),
          const SizedBox(height: 16),
          _PasswordField(controller: _password, label: 'New password'),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('complete-reset'),
            onPressed: auth.busy || !_canCompleteReset
                ? null
                : () async {
                    final ok = await auth.resetPassword(
                      _token.text.trim(),
                      _password.text,
                    );
                    if (!context.mounted) return;
                    if (ok) Navigator.of(context).pop();
                  },
            child: const Text('Set new password'),
          ),
        ],
      ],
    );
  }
}

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user!;
    return Scaffold(
      appBar: _appBar(context),
      body: _PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CircleAvatar(radius: 32, child: Icon(Icons.person, size: 32)),
            const SizedBox(height: 16),
            Text(
              user.email,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.verified_outlined, size: 18),
                SizedBox(width: 6),
                Text('Email verified'),
              ],
            ),
            const SizedBox(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text('Google'),
              subtitle: Text(user.googleLinked ? 'Linked' : 'Not linked'),
              trailing: user.hasPassword
                  ? TextButton(
                      onPressed: auth.busy
                          ? null
                          : () => _confirmGoogleChange(
                              context,
                              auth,
                              user.googleLinked,
                            ),
                      child: Text(user.googleLinked ? 'Unlink' : 'Link'),
                    )
                  : null,
            ),
            const Divider(),
            OutlinedButton.icon(
              key: const Key('community-button'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'community'),
                  builder: (_) => CommunityScreen(
                    api: SocialApi(
                      auth.baseUrl,
                      PlatformClientMetadataProvider(SecureSessionStorage()),
                      accessToken: () => auth.accessToken,
                      refreshSession: auth.refreshForAuthenticatedRequest,
                      invalidateSession: auth.invalidateFromTransport,
                    ),
                  ),
                ),
              ),
              icon: const Icon(Icons.people_outline),
              label: const Text('Profiles and preferences'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('music-devices-button'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'music'),
                  builder: (_) => MusicDevicesScreen(
                    api: ProviderApi(
                      auth.baseUrl,
                      PlatformClientMetadataProvider(SecureSessionStorage()),
                      accessToken: () => auth.accessToken,
                      refreshSession: auth.refreshForAuthenticatedRequest,
                      invalidateSession: auth.invalidateFromTransport,
                    ),
                  ),
                ),
              ),
              icon: const Icon(Icons.headphones_outlined),
              label: const Text('Music and devices'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('control-sharing-button'),
              onPressed: () {
                final metadata = PlatformClientMetadataProvider(
                  SecureSessionStorage(),
                );
                final social = SocialApi(
                  auth.baseUrl,
                  metadata,
                  accessToken: () => auth.accessToken,
                  refreshSession: auth.refreshForAuthenticatedRequest,
                  invalidateSession: auth.invalidateFromTransport,
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'control'),
                    builder: (_) => ControlScreen(
                      api: ControlApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      currentUserId: auth.user!.id,
                      loadFriends: () async => (await social.friends())
                          .whereType<Map<String, Object?>>()
                          .toList(),
                      realtime: ControlRealtime(
                        baseUrl: auth.baseUrl,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Control / Device Sharing'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('track-vote-button'),
              onPressed: () {
                final api = VoteEventsApi(
                  auth.baseUrl,
                  PlatformClientMetadataProvider(SecureSessionStorage()),
                  accessToken: () => auth.accessToken,
                  refreshSession: auth.refreshForAuthenticatedRequest,
                  invalidateSession: auth.invalidateFromTransport,
                );
                final metadata = PlatformClientMetadataProvider(
                  SecureSessionStorage(),
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'vote_events'),
                    builder: (_) => VoteEventsScreen(
                      api: api,
                      currentUserId: auth.user!.id,
                      realtime: VoteEventsRealtime(
                        baseUrl: auth.baseUrl,
                        accessToken: () => auth.accessToken,
                        refreshSession: () async {
                          await auth.refreshForAuthenticatedRequest();
                        },
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      providerApi: ProviderApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      socialApi: SocialApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.how_to_vote_outlined),
              label: const Text('Track Vote'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('playlists-button'),
              onPressed: () {
                final metadata = PlatformClientMetadataProvider(
                  SecureSessionStorage(),
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'playlists'),
                    builder: (_) => PlaylistScreen(
                      api: PlaylistApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      currentUserId: auth.user!.id,
                      socialApi: SocialApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      realtime: PlaylistRealtime(
                        baseUrl: auth.baseUrl,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.queue_music_outlined),
              label: const Text('Playlists'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('logout-button'),
              onPressed: auth.busy ? null : auth.logout,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('sessions-button'),
              onPressed: () {
                final metadata = PlatformClientMetadataProvider(
                  SecureSessionStorage(),
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'sessions'),
                    builder: (_) => SessionsScreen(
                      api: SessionApi(
                        auth.baseUrl,
                        metadata,
                        accessToken: () => auth.accessToken,
                        refreshSession: auth.refreshForAuthenticatedRequest,
                        invalidateSession: auth.invalidateFromTransport,
                      ),
                      logoutCurrent: auth.logout,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.security_outlined),
              label: const Text('Sessions & devices'),
            ),
            _Feedback(auth: auth),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmGoogleChange(
    BuildContext context,
    AuthController auth,
    bool unlink,
  ) async {
    final password = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(unlink ? 'Unlink Google' : 'Link Google'),
        content: _PasswordField(
          controller: password,
          label: 'Confirm current password',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(unlink ? 'Unlink' : 'Continue'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (unlink) {
        await auth.unlinkGoogle(password.text);
      } else {
        await auth.linkGoogle(password.text);
      }
    }
    password.dispose();
  }
}

class BackendSettingsScreen extends ConsumerStatefulWidget {
  const BackendSettingsScreen({
    this.healthGateway,
    this.navigator,
    this.embedded = false,
    super.key,
  });

  final HealthGateway? healthGateway;
  final MusicRoomSectionNavigator? navigator;
  final bool embedded;

  @override
  ConsumerState<BackendSettingsScreen> createState() =>
      _BackendSettingsScreenState();
}

class _BackendSettingsScreenState extends ConsumerState<BackendSettingsScreen> {
  late final TextEditingController _url;
  String _health = 'Not checked';
  bool _checking = false;
  Uri? _checkedBaseUrl;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(
      text: ref.read(authControllerProvider).baseUrl.toString(),
    );
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final baseUrl = ApiConfig.parseBaseUrl(_url.text);
      final result = await (widget.healthGateway ?? HttpHealthGateway()).check(
        baseUrl,
      );
      _health = '${result.service} ${result.version} is ${result.status}';
      _checkedBaseUrl = baseUrl;
    } on FormatException catch (error) {
      _health = error.message.toString();
      _checkedBaseUrl = null;
    } on Object {
      _health = 'That backend could not be reached. Check the URL and retry.';
      _checkedBaseUrl = null;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _apply() async {
    final auth = ref.read(authControllerProvider);
    Uri candidate;
    try {
      candidate = ApiConfig.parseBaseUrl(_url.text);
    } on FormatException catch (error) {
      setState(() => _health = error.message.toString());
      return;
    }
    if (_checkedBaseUrl != candidate) {
      setState(
        () => _health = 'Check this backend successfully before applying it.',
      );
      return;
    }
    if (candidate == auth.baseUrl) {
      if (mounted) Navigator.pop(context);
      return;
    }
    if (auth.phase == AuthPhase.authenticated) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change backend?'),
          content: const SingleChildScrollView(
            child: Text(
              'Changing backend signs out this account and closes live collaboration connections. You will need to sign in again on the selected backend.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Change and sign out'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await auth.changeBackendUrl(candidate.toString());
    // Signing out already closed every pushed screen (see MusicRoomApp); popping
    // again would remove the root route, so only pop while still on top.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final body = _PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Current backend',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          Text(auth.baseUrl.toString()),
          const SizedBox(height: 16),
          TextField(
            key: const Key('backend-url'),
            controller: _url,
            onChanged: (_) => setState(() => _checkedBaseUrl = null),
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              prefixIcon: Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _checking ? null : _check,
            icon: const Icon(Icons.wifi_tethering),
            label: const Text('Check connection'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _checking ? null : _apply,
            child: const Text('Use this backend'),
          ),
          const SizedBox(height: 24),
          Text(_health),
        ],
      ),
    );
    if (widget.embedded) return body;
    final navigator = widget.navigator;
    if (navigator == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Backend settings')),
        body: body,
      );
    }
    return MusicRoomSectionScaffold(
      title: 'Backend settings',
      auth: auth,
      section: MusicRoomSection.settings,
      navigator: navigator,
      embedded: widget.embedded,
      body: body,
    );
  }
}

class _AuthFormScaffold extends StatelessWidget {
  const _AuthFormScaffold({
    required this.title,
    required this.auth,
    required this.children,
  });

  final String title;
  final AuthController auth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...children,
            _Feedback(auth: auth),
          ],
        ),
      ),
    );
  }
}

class _PageBody extends StatelessWidget {
  const _PageBody({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmailField extends StatelessWidget {
  const _EmailField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('email-field'),
      controller: controller,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      decoration: const InputDecoration(labelText: 'Email'),
    );
  }
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: Key('${label.toLowerCase().replaceAll(' ', '-')}-field'),
      controller: controller,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: const [AutofillHints.password],
      decoration: InputDecoration(labelText: label),
    );
  }
}

class _Feedback extends ConsumerStatefulWidget {
  const _Feedback({required this.auth});

  final AuthController auth;

  @override
  ConsumerState<_Feedback> createState() => _FeedbackState();
}

class _FeedbackState extends ConsumerState<_Feedback> {
  String? _lastToast;

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    if (auth.busy) {
      return const Padding(
        padding: EdgeInsets.only(top: 20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    _maybeShowSuccessToast();
    final error = auth.error;
    if (error == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Card(
        key: const Key('auth-feedback'),
        color: scheme.errorContainer,
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Icon(
                  Icons.error_outline,
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: scheme.onErrorContainer),
                      ),
                      if (auth.fieldErrors.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        for (final fieldError in auth.fieldErrors)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('•'),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    fieldError.message,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: scheme.onErrorContainer,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: ref.read(authControllerProvider).clearFeedback,
                icon: Icon(
                  Icons.close,
                  size: 20,
                  color: scheme.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _maybeShowSuccessToast() {
    final message = widget.auth.message;
    if (message == null) {
      _lastToast = null;
      return;
    }
    if (widget.auth.error != null || message == _lastToast) return;
    _lastToast = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scheme = Theme.of(context).colorScheme;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Row(
              children: [
                Icon(Icons.check_circle_outline, color: scheme.onPrimary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: scheme.onPrimary),
                  ),
                ),
              ],
            ),
          ),
        );
    });
  }
}

PreferredSizeWidget _appBar(BuildContext context, {List<Widget>? actions}) {
  return AppBar(
    title: const Row(
      children: [
        Icon(Icons.library_music_outlined),
        SizedBox(width: 12),
        Text('Music Room'),
      ],
    ),
    actions: actions,
  );
}

Future<void> _open(BuildContext context, String name, Widget screen) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => screen,
    ),
  );
}
