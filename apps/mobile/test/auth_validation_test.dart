import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/domain/auth_validation.dart';

void main() {
  test('email validation accepts common addresses and trims whitespace', () {
    expect(AuthValidation.isValidEmail('listener@example.com'), isTrue);
    expect(AuthValidation.isValidEmail(' listener@example.com '), isTrue);
    expect(
      AuthValidation.isValidEmail('first.last+tag@sub.example.co'),
      isTrue,
    );
  });

  test(
    'email validation rejects empty, malformed, and oversized addresses',
    () {
      expect(AuthValidation.isValidEmail(''), isFalse);
      expect(AuthValidation.isValidEmail('listener'), isFalse);
      expect(AuthValidation.isValidEmail('listener@'), isFalse);
      expect(AuthValidation.isValidEmail('listener@example'), isFalse);
      expect(AuthValidation.isValidEmail('listener @example.com'), isFalse);
      expect(AuthValidation.isValidEmail("${'a' * 310}@example.com"), isFalse);
    },
  );

  test('password validation mirrors the backend 12 to 128 rule', () {
    expect(AuthValidation.isValidPassword(''), isFalse);
    expect(AuthValidation.isValidPassword('a' * 11), isFalse);
    expect(AuthValidation.isValidPassword('a' * 12), isTrue);
    expect(AuthValidation.isValidPassword('a' * 128), isTrue);
    expect(AuthValidation.isValidPassword('a' * 129), isFalse);
  });

  test('token validation mirrors the backend 40 to 512 rule', () {
    expect(AuthValidation.isValidToken('a' * 39), isFalse);
    expect(AuthValidation.isValidToken('a' * 40), isTrue);
    expect(AuthValidation.isValidToken(" ${'a' * 40} "), isTrue);
    expect(AuthValidation.isValidToken('a' * 512), isTrue);
    expect(AuthValidation.isValidToken('a' * 513), isFalse);
  });
}
