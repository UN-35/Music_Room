import 'package:flutter/material.dart';

import 'config/api_config.dart';
import 'health/health_client.dart';
import 'health/health_screen.dart';

class MusicRoomApp extends StatelessWidget {
  const MusicRoomApp({
    super.key,
    this.healthGateway,
    this.initialBaseUrl = ApiConfig.configuredBaseUrl,
  });

  final HealthGateway? healthGateway;
  final String initialBaseUrl;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Music Room',
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087F8C),
          surface: const Color(0xFFF7F8F8),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F3F3),
        useMaterial3: true,
      ),
      home: HealthScreen(
        gateway: healthGateway ?? HttpHealthGateway(),
        initialBaseUrl: initialBaseUrl,
      ),
    );
  }
}
