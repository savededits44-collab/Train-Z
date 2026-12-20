import 'dart:math';

/// Generates professional, chronologically sortable, collision-free document IDs
/// with human-readable collection prefixes (e.g., `booking_20261220_154815_a3f9c2`).
///
/// Note: UID-keyed collections (`users`, `client_profiles`, `trainer_profiles`,
/// `session_credits`, `email_otps`) intentionally keep Firebase Auth `uid` as
/// their document ID for security-rule ownership checks, and use `displayTitle`
/// + `referenceCode` fields for human-readable labeling in Firebase Console.
class FirestoreIdGenerator {
  FirestoreIdGenerator._();

  static final Random _random = Random.secure();
  static const String _alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';

  static String generate(String prefix) {
    final now = DateTime.now().toUtc();
    final date =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    final time =
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final suffix = List.generate(
      6,
      (_) => _alphabet[_random.nextInt(_alphabet.length)],
    ).join();

    return '${prefix}_${date}_${time}_$suffix';
  }

  static String booking() => generate('booking');
  static String payment() => generate('payment');
  static String purchasedPackage() => generate('package');
  static String trainingPlan() => generate('plan');
  static String notification() => generate('notif');
  static String review() => generate('review');
  static String reviewReport() => generate('report');
  static String supportTicket() => generate('ticket');
  static String supportMessage() => generate('msg');
  static String chatMessage() => generate('msg');
  static String creditTransaction() => generate('tx');
  static String certificate() => generate('cert');
  static String clientNote() => generate('note');
  static String clientProgress() => generate('progress');
  static String deletionRequest() => generate('deletion');
  static String gymSession() => generate('gym_session');
}
