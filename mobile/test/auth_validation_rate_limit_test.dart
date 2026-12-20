import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/errors/app_exceptions.dart';
import 'package:trainuspro/core/security/auth_rate_limiter.dart';
import 'package:trainuspro/core/utils/validators.dart';

void main() {
  group('Validators', () {
    test('rejects invalid emails and accepts normalized corporate emails', () {
      expect(Validators.validateEmail(''), isNotNull);
      expect(Validators.validateEmail('bad@email'), isNotNull);
      expect(Validators.validateEmail('a..b@domain.com'), isNotNull);
      expect(Validators.validateEmail('user@domain.com'), isNull);
      expect(Validators.sanitizeEmail('  User@Example.COM '), 'user@example.com');
    });

    test('enforces strong password policy on registration', () {
      expect(Validators.validatePassword('123456'), isNotNull);
      expect(Validators.validatePassword('password1!'), isNotNull); // missing uppercase
      expect(Validators.validatePassword('PASSWORD1!'), isNotNull); // missing lowercase
      expect(Validators.validatePassword('Password!'), isNotNull); // missing digit
      expect(Validators.validatePassword('Password1'), isNotNull); // missing symbol
      expect(Validators.validatePassword(' Password1!'), isNotNull); // leading space
      expect(Validators.validatePassword('StrongPass1!'), isNull);
    });

    test('validates names and blocks digits/scripts', () {
      expect(Validators.validateName('A'), isNotNull);
      expect(Validators.validateName('John123'), isNotNull);
      expect(Validators.validateName('<script>'), isNotNull);
      expect(Validators.validateName("Imran O'Connor-Khan"), isNull);
    });

    test('validates phone numbers and rejects repeated dummy digits', () {
      expect(Validators.validatePhone('0000000000'), isNotNull);
      expect(Validators.validatePhone('1234567890'), isNotNull);
      expect(Validators.validatePhone('+91 98765 43210'), isNull);
      expect(Validators.validatePhone('9876543210'), isNull);
    });

    test('validates 6-digit numeric OTP codes', () {
      expect(Validators.validateOtp(''), isNotNull);
      expect(Validators.validateOtp('12345'), isNotNull);
      expect(Validators.validateOtp('1234567'), isNotNull);
      expect(Validators.validateOtp('12ab56'), isNotNull);
      expect(Validators.validateOtp('482910'), isNull);
    });
  });

  group('AuthRateLimiter', () {
    setUp(() {
      AuthRateLimiter.instance.resetForTesting();
    });

    test('locks login after 5 failed attempts and clears on success', () async {
      const email = 'athlete@trainz.com';
      await AuthRateLimiter.instance.ensureAllowed('login', email);

      for (var i = 0; i < 5; i++) {
        await AuthRateLimiter.instance.recordAttemptFailure('login', email);
      }

      await expectLater(
        AuthRateLimiter.instance.ensureAllowed('login', email),
        throwsA(isA<AuthException>()),
      );

      await AuthRateLimiter.instance.recordSuccess('login', email);
      await AuthRateLimiter.instance.ensureAllowed('login', email);
    });

    test('prevents concurrent duplicate submissions', () {
      expect(AuthRateLimiter.instance.tryBegin('login', 'a@b.com'), isTrue);
      expect(AuthRateLimiter.instance.tryBegin('login', 'a@b.com'), isFalse);
      AuthRateLimiter.instance.end('login', 'a@b.com');
      expect(AuthRateLimiter.instance.tryBegin('login', 'a@b.com'), isTrue);
      AuthRateLimiter.instance.end('login', 'a@b.com');
    });
  });
}
