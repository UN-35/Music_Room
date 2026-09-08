import 'package:flutter_riverpod/legacy.dart';

import 'auth_controller.dart';

final authControllerProvider = ChangeNotifierProvider<AuthController>((ref) {
  throw StateError('AuthController must be provided at the application root.');
});
