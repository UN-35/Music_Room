abstract final class AuthValidation {
  static const int emailMaxLength = 320;
  static const int passwordMinLength = 12;
  static const int passwordMaxLength = 128;
  static const int tokenMinLength = 40;
  static const int tokenMaxLength = 512;

  static final RegExp _emailPattern = RegExp(
    r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~.-]+@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)+$",
  );

  static bool isValidEmail(String value) {
    final email = value.trim();
    return email.isNotEmpty &&
        email.length <= emailMaxLength &&
        _emailPattern.hasMatch(email);
  }

  static bool isValidPassword(String value) =>
      value.length >= passwordMinLength && value.length <= passwordMaxLength;

  static bool isValidToken(String value) {
    final token = value.trim();
    return token.length >= tokenMinLength && token.length <= tokenMaxLength;
  }
}
