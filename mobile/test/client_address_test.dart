import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/constants/app_constants.dart';
import 'package:trainuspro/shared/models/booking_model.dart';
import 'package:trainuspro/shared/models/city_model.dart';
import 'package:trainuspro/shared/models/client_address_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  group('ClientAddressModel validation', () {
    final launchCities = AppConstants.initialLaunchCities
        .map((c) => CityModel.fromMap(c, id: c['id'] as String))
        .toList();

    test('validates flat/house number', () {
      expect(ClientAddressModel.validateFlatNo(''), isNotNull);
      expect(ClientAddressModel.validateFlatNo('   '), isNotNull);
      expect(ClientAddressModel.validateFlatNo('A-402'), isNull);
    });

    test('validates building/society name', () {
      expect(ClientAddressModel.validateBuilding(''), isNotNull);
      expect(ClientAddressModel.validateBuilding('X'), isNotNull);
      expect(ClientAddressModel.validateBuilding('Emerald Heights'), isNull);
    });

    test('validates area', () {
      expect(ClientAddressModel.validateArea(''), isNotNull);
      expect(ClientAddressModel.validateArea('A'), isNotNull);
      expect(ClientAddressModel.validateArea('Kalyani Nagar'), isNull);
    });

    test('validates 6-digit PIN code strictly', () {
      expect(ClientAddressModel.validatePincode(''), isNotNull);
      expect(ClientAddressModel.validatePincode('41100'), isNotNull);
      expect(ClientAddressModel.validatePincode('4110067'), isNotNull);
      expect(ClientAddressModel.validatePincode('41100A'), isNotNull);
      expect(ClientAddressModel.validatePincode('411006'), isNull);
    });

    test('validates custom label for Other option', () {
      expect(ClientAddressModel.validateCustomLabel(''), isNotNull);
      expect(ClientAddressModel.validateCustomLabel('A'), isNotNull);
      expect(
        ClientAddressModel.validateCustomLabel('A' * 31),
        isNotNull,
      );
      expect(ClientAddressModel.validateCustomLabel('Parents Home'), isNull);
    });

    test('enforces active service area with exact message', () {
      expect(
        ClientAddressModel.validateCity('Pune', activeCities: launchCities),
        isNull,
      );
      expect(
        ClientAddressModel.validateCity('pune city', activeCities: launchCities),
        isNull,
      );
      expect(
        ClientAddressModel.validateCity('Mumbai', activeCities: launchCities),
        ClientAddressModel.outOfServiceAreaMessage,
      );
      expect(
        ClientAddressModel.validateCity('Jaipur', activeCities: launchCities),
        'We are not in your area yet',
      );
    });
  });

  group('ClientAddressModel serialization & privacy projection', () {
    final sample = ClientAddressModel(
      id: 'addr_1',
      label: 'Home',
      flatNo: 'Flat 402',
      building: 'Emerald Heights',
      area: 'Kalyani Nagar',
      city: 'Pune',
      pincode: '411006',
      landmark: 'Central Avenue',
      location: const GeoPoint(18.5463, 73.9033),
      isDefault: true,
    );

    test('toPublicBookingMap exposes ONLY area and city pre-payment', () {
      final projected = sample.toPublicBookingMap();

      expect(projected['addressId'], 'addr_1');
      expect(projected['label'], 'Home');
      expect(projected['area'], 'Kalyani Nagar');
      expect(projected['city'], 'Pune');
      expect(projected['isExactShared'], isFalse);

      expect(projected.containsKey('flatNo'), isFalse);
      expect(projected.containsKey('building'), isFalse);
      expect(projected.containsKey('pincode'), isFalse);
      expect(projected.containsKey('landmark'), isFalse);
      expect(projected.containsKey('location'), isFalse);
    });

    test('formats publicAreaCity and fullAddress correctly', () {
      expect(sample.publicAreaCity, 'Kalyani Nagar, Pune');
      expect(
        sample.fullAddress,
        'Flat 402, Emerald Heights, Kalyani Nagar, Near Central Avenue, Pune - 411006',
      );

      final noLandmark = sample.copyWith(landmark: '');
      expect(
        noLandmark.fullAddress,
        'Flat 402, Emerald Heights, Kalyani Nagar, Pune - 411006',
      );
    });

    test('fromMap round-trips fields accurately', () {
      final map = sample.toMap(isNew: true);
      final parsed = ClientAddressModel.fromMap(map, id: 'addr_1');

      expect(parsed.id, 'addr_1');
      expect(parsed.label, 'Home');
      expect(parsed.flatNo, 'Flat 402');
      expect(parsed.building, 'Emerald Heights');
      expect(parsed.area, 'Kalyani Nagar');
      expect(parsed.city, 'Pune');
      expect(parsed.pincode, '411006');
      expect(parsed.landmark, 'Central Avenue');
      expect(parsed.location.latitude, closeTo(18.5463, 0.0001));
      expect(parsed.location.longitude, closeTo(73.9033, 0.0001));
      expect(parsed.isDefault, isTrue);
    });

    test('normalizeSingleDefault keeps strictly one default address', () {
      final a1 = sample.copyWith(id: 'a1', isDefault: true);
      final a2 = sample.copyWith(id: 'a2', label: 'Office', isDefault: true);
      final a3 = sample.copyWith(id: 'a3', label: 'Studio', isDefault: false);

      final normalized = ClientAddressModel.normalizeSingleDefault([a1, a2, a3]);
      expect(normalized.where((a) => a.isDefault).length, 1);
      expect(normalized.firstWhere((a) => a.isDefault).id, 'a1');

      final promoted = ClientAddressModel.normalizeSingleDefault(
        [a1, a2, a3],
        preferredDefaultId: 'a3',
      );
      expect(promoted.where((a) => a.isDefault).length, 1);
      expect(promoted.firstWhere((a) => a.isDefault).id, 'a3');
    });

    test('BookingModel hides exact address before payment and reveals after', () {
      final prePayment = BookingModel(
        id: 'b1',
        clientId: 'c1',
        trainerId: 't1',
        clientGender: Gender.male,
        trainerGender: Gender.male,
        sessionDate: DateTime(2027, 1, 10),
        startTime: '07:00 AM',
        endTime: '08:00 AM',
        workoutLocation: sample.toPublicBookingMap(),
      );

      expect(prePayment.hasWorkoutLocation, isTrue);
      expect(prePayment.isExactAddressShared, isFalse);
      expect(prePayment.displayLocation, 'Kalyani Nagar, Pune');

      final postPayment = prePayment.copyWith(
        workoutLocation: {
          ...sample.toPublicBookingMap(),
          'isExactShared': true,
          'fullAddress': sample.fullAddress,
        },
        exactAddress: sample.fullAddress,
      );

      expect(postPayment.isExactAddressShared, isTrue);
      expect(postPayment.displayLocation, sample.fullAddress);
    });
  });

  group('Firestore security rules: users/{uid}/addresses/{addressId}', () {
    test('restricts read and write strictly to owner (trainers denied)', () {
      final rulesFile = File('../firestore.rules');
      expect(rulesFile.existsSync(), isTrue);
      final rules = rulesFile.readAsStringSync();

      // Verify nested inside match /users/{userId}
      final usersMatch = RegExp(
        r'match\s+/users/\{userId\}\s*\{([\s\S]*?)\n\s{4}\}',
      ).firstMatch(rules);
      expect(usersMatch, isNotNull, reason: 'users/{userId} rule block missing');

      final usersBlock = usersMatch!.group(1)!;
      final addressesMatch = RegExp(
        r'match\s+/addresses/\{addressId\}\s*\{([\s\S]*?)\}',
      ).firstMatch(usersBlock);
      expect(
        addressesMatch,
        isNotNull,
        reason: 'match /addresses/{addressId} must be nested under users/{userId}',
      );

      final addressRuleBody = addressesMatch!.group(1)!;
      expect(
        addressRuleBody,
        contains('allow read, write: if isOwner(userId) && isActiveCaller();'),
      );
      expect(addressRuleBody.contains('isAdmin'), isFalse);
      expect(addressRuleBody.contains('TRAINER'), isFalse);
      expect(addressRuleBody.contains('isAuthenticated'), isFalse);
    });
  });
}
