import 'package:flutter/material.dart';

import '../config/api_config.dart';
import 'health_client.dart';

enum _ConnectionState { idle, checking, connected, failed }

class HealthScreen extends StatefulWidget {
  const HealthScreen({
    required this.gateway,
    required this.initialBaseUrl,
    super.key,
  });

  final HealthGateway gateway;
  final String initialBaseUrl;

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  late final TextEditingController _baseUrlController;
  _ConnectionState _connectionState = _ConnectionState.idle;
  String _statusMessage = 'Not checked';

  @override
  void initState() {
    super.initState();
    _baseUrlController = TextEditingController(text: widget.initialBaseUrl);
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    super.dispose();
  }

  Future<void> _checkConnection() async {
    Uri baseUrl;
    try {
      baseUrl = ApiConfig.parseBaseUrl(_baseUrlController.text);
    } on FormatException catch (error) {
      setState(() {
        _connectionState = _ConnectionState.failed;
        _statusMessage = error.message.toString();
      });
      return;
    }

    setState(() {
      _connectionState = _ConnectionState.checking;
      _statusMessage = 'Contacting ${ApiConfig.healthEndpoint(baseUrl)}';
    });

    try {
      final health = await widget.gateway.check(baseUrl);
      if (!mounted) return;
      setState(() {
        _connectionState = _ConnectionState.connected;
        _statusMessage =
            '${health.service} ${health.version} is ${health.status}';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _connectionState = _ConnectionState.failed;
        _statusMessage = error is HealthCheckException
            ? error.message
            : 'Backend is unreachable.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF202728),
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.library_music_outlined),
            SizedBox(width: 12),
            Text('Music Room'),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'API connection',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Backend health',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _baseUrlController,
                      decoration: const InputDecoration(
                        labelText: 'Backend URL',
                        prefixIcon: Icon(Icons.dns_outlined),
                      ),
                      keyboardType: TextInputType.url,
                      onSubmitted: (_) => _checkConnection(),
                      textInputAction: TextInputAction.done,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _connectionState == _ConnectionState.checking
                          ? null
                          : _checkConnection,
                      icon: _connectionState == _ConnectionState.checking
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering),
                      label: const Text('Check connection'),
                    ),
                    const SizedBox(height: 24),
                    _StatusPanel(
                      state: _connectionState,
                      message: _statusMessage,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.state, required this.message});

  final _ConnectionState state;
  final String message;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (state) {
      _ConnectionState.idle => (
        Icons.radio_button_unchecked,
        const Color(0xFF566062),
        'Idle',
      ),
      _ConnectionState.checking => (
        Icons.sync,
        const Color(0xFF9A6700),
        'Checking',
      ),
      _ConnectionState.connected => (
        Icons.check_circle_outline,
        const Color(0xFF137333),
        'Connected',
      ),
      _ConnectionState.failed => (
        Icons.error_outline,
        Theme.of(context).colorScheme.error,
        'Unavailable',
      ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: color.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(message),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
