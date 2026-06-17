class Validators {
  static final RegExp _emailRegex = RegExp(r'^[\w-.]+@([\w-]+\.)+[\w-]{2,4}$');
  static final RegExp _upper = RegExp(r'[A-Z]');
  static final RegExp _lower = RegExp(r'[a-z]');
  static final RegExp _digit = RegExp(r'\d');

  static bool hasUpperCase(String v) => _upper.hasMatch(v);
  static bool hasLowerCase(String v) => _lower.hasMatch(v);
  static bool hasDigit(String v) => _digit.hasMatch(v);

  static bool hasSpecialChar(String v) {
    return v.codeUnits.any((c) =>
      (c >= 33 && c <= 47) ||    // ! " # $ % & ' ( ) * + , - . /
      (c >= 58 && c <= 64) ||    // : ; < = > ? @
      (c >= 91 && c <= 96) ||    // [ \ ] ^ _ `
      (c >= 123 && c <= 126));   // { | } ~
  }

  static const int minPasswordLength = 8;
  static const int maxPasswordLength = 128;

  static String? email(String? value) {
    if (value == null || value.trim().isEmpty) return 'Email is required';
    if (!_emailRegex.hasMatch(value.trim())) return 'Enter a valid email address';
    return null;
  }

  static String? password(String? value) {
    if (value == null || value.isEmpty) return 'Password is required';
    if (value.length < minPasswordLength) return 'At least $minPasswordLength characters required';
    if (value.length > maxPasswordLength) return 'Maximum $maxPasswordLength characters';
    if (!hasUpperCase(value)) return 'Must contain an uppercase letter';
    if (!hasLowerCase(value)) return 'Must contain a lowercase letter';
    if (!hasDigit(value)) return 'Must contain a digit';
    if (!hasSpecialChar(value)) return 'Must contain a special character';
    return null;
  }

  static String? confirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) return 'Please confirm your password';
    if (value != password) return 'Passwords do not match';
    return null;
  }

  static String? amount(String? value) {
    if (value == null || value.isEmpty) return 'Amount is required';
    final amount = double.tryParse(value.replaceAll(',', ''));
    if (amount == null || amount <= 0) return 'Enter a valid amount';
    return null;
  }

  static String? required(String? value, [String field = 'This field']) {
    if (value == null || value.trim().isEmpty) return '$field is required';
    return null;
  }

  /// Returns password strength score 0-6
  static int passwordStrength(String pass) {
    int score = 0;
    if (pass.length >= minPasswordLength) score++;
    if (hasUpperCase(pass)) score++;
    if (hasLowerCase(pass)) score++;
    if (hasDigit(pass)) score++;
    if (hasSpecialChar(pass)) score++;
    if (pass.length >= 12) score++;
    return score;
  }
}
