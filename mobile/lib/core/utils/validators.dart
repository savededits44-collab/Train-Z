/// Corporate-grade input validation and sanitization helpers for forms,
/// registration, login, and onboarding.
class Validators {
  Validators._();

  static final RegExp _emailRegExp = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$",
  );

  // Supports letters, spaces, dots, apostrophes, and hyphens; blocks digits & scripts.
  static final RegExp _nameRegExp = RegExp(
    r"^[a-zA-Z\u00C0-\u024F]+(?:[ '\-.][a-zA-Z\u00C0-\u024F]+)*\.?$",
  );

  static final RegExp _indianPhoneRegExp = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _e164PhoneRegExp = RegExp(r'^\+[1-9]\d{7,14}$');
  static final RegExp _repeatedDigitsRegExp = RegExp(r'^(\d)\1{7,}$');

  static final RegExp _uppercaseRegExp = RegExp(r'[A-Z]');
  static final RegExp _lowercaseRegExp = RegExp(r'[a-z]');
  static final RegExp _digitRegExp = RegExp(r'\d');
  static final RegExp _specialCharRegExp = RegExp(r'''[!@#$%^&*(),.?":{}|<>\-_=+\[\]\\/;~`]''');

  static String sanitizeEmail(String value) => value.trim().toLowerCase();

  static String sanitizeName(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String sanitizePhone(String value) =>
      value.trim().replaceAll(RegExp(r'[\s\-()]'), '');

  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email address is required.';
    }
    final clean = sanitizeEmail(value);
    if (clean.length > 254) {
      return 'Email address must not exceed 254 characters.';
    }
    if (clean.contains('..') || !_emailRegExp.hasMatch(clean)) {
      return 'Please enter a valid email address.';
    }
    final tld = clean.split('.').last;
    if (tld.length < 2) {
      return 'Please enter a valid email domain.';
    }
    return null;
  }

  /// Strong password policy for account creation and password updates.
  static String? validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required.';
    }
    if (value != value.trim()) {
      return 'Password must not start or end with spaces.';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    if (value.length > 128) {
      return 'Password must not exceed 128 characters.';
    }
    if (!_uppercaseRegExp.hasMatch(value)) {
      return 'Password must include at least 1 uppercase letter (A-Z).';
    }
    if (!_lowercaseRegExp.hasMatch(value)) {
      return 'Password must include at least 1 lowercase letter (a-z).';
    }
    if (!_digitRegExp.hasMatch(value)) {
      return 'Password must include at least 1 number (0-9).';
    }
    if (!_specialCharRegExp.hasMatch(value)) {
      return 'Password must include at least 1 special character (e.g. @, #, !, \$).';
    }
    return null;
  }

  /// Login password check (keeps backward compatibility for older accounts while blocking empty/oversized payloads).
  static String? validateLoginPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required.';
    }
    if (value.length > 128) {
      return 'Password exceeds maximum allowed length.';
    }
    return null;
  }

  static String? validateConfirmPassword(String? password, String? confirmPassword) {
    if (confirmPassword == null || confirmPassword.isEmpty) {
      return 'Please confirm your password.';
    }
    if (password != confirmPassword) {
      return 'Passwords do not match. Please re-enter.';
    }
    return null;
  }

  static String? validateName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Full name is required.';
    }
    final clean = sanitizeName(value);
    if (clean.length < 2) {
      return 'Name must be at least 2 characters.';
    }
    if (clean.length > 60) {
      return 'Name must not exceed 60 characters.';
    }
    if (!_nameRegExp.hasMatch(clean)) {
      return 'Name may only contain letters, spaces, hyphens, or apostrophes.';
    }
    return null;
  }

  static String? validatePhone(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Phone number is required.';
    }
    var clean = sanitizePhone(value);
    final digitsOnly = clean.replaceAll('+', '');
    if (_repeatedDigitsRegExp.hasMatch(digitsOnly)) {
      return 'Please enter a valid, active phone number.';
    }
    if (clean.startsWith('+91') && clean.length == 13) {
      final local = clean.substring(3);
      if (_indianPhoneRegExp.hasMatch(local)) return null;
      return 'Please enter a valid 10-digit Indian mobile number.';
    }
    if (clean.startsWith('0') && clean.length == 11) {
      clean = clean.substring(1);
    }
    if (_indianPhoneRegExp.hasMatch(clean) || _e164PhoneRegExp.hasMatch(clean)) {
      return null;
    }
    return 'Please enter a valid 10-digit mobile number (or +country code).';
  }

  static String? validateTrainerAge(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your age in years.';
    }
    final age = int.tryParse(value.trim());
    if (age == null) {
      return 'Age must be a whole number.';
    }
    if (age < 18 || age > 80) {
      return 'Trainers must be between 18 and 80 years old.';
    }
    return null;
  }

  static String? validateTrainerExperience(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your years of training experience.';
    }
    final exp = double.tryParse(value.trim());
    if (exp == null || exp.isNaN || exp.isInfinite || exp < 0 || exp > 60) {
      return 'Please enter valid years of training experience (0–60).';
    }
    return null;
  }

  static String? validateOtp(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter the 6-digit verification code.';
    }
    final clean = value.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
      return 'Verification code must be exactly 6 digits.';
    }
    return null;
  }
}
