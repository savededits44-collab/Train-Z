import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import '../../../services/client_address_service.dart';
import '../../../services/location_service.dart';
import '../../../shared/models/client_address_model.dart';

class ReverseGeocodeResult {
  final String area;
  final String city;
  final String pincode;
  final String building;

  const ReverseGeocodeResult({
    this.area = '',
    this.city = '',
    this.pincode = '',
    this.building = '',
  });
}

/// Manages Workout Location map state, lazy GPS permissions, reverse geocoding,
/// service-area checks, and duplicate-safe Firestore saves.
class ClientAddressController extends ChangeNotifier {
  final ClientAddressService _addressService;
  final Geocoding _geocoding;

  ClientAddressController({
    ClientAddressService? addressService,
    Geocoding? geocoding,
  })  : _addressService = addressService ?? ClientAddressService.instance,
        _geocoding = geocoding ?? Geocoding();

  bool _isLocating = false;
  bool _isGeocoding = false;
  bool _isSaving = false;
  bool _needsAppSettings = false;
  bool _needsLocationSettings = false;
  bool _isOutsideServiceArea = false;

  String? _locationError;
  String? _geocodeError;
  String? _saveError;

  double _latitude = LocationService.puneDefault.latitude ?? 18.5204;
  double _longitude = LocationService.puneDefault.longitude ?? 73.8567;
  int _geocodeToken = 0;

  bool get isLocating => _isLocating;
  bool get isGeocoding => _isGeocoding;
  bool get isSaving => _isSaving;
  bool get needsAppSettings => _needsAppSettings;
  bool get needsLocationSettings => _needsLocationSettings;
  bool get isOutsideServiceArea => _isOutsideServiceArea;

  String? get locationError => _locationError;
  String? get geocodeError => _geocodeError;
  String? get saveError => _saveError;

  double get latitude => _latitude;
  double get longitude => _longitude;

  void setCoordinates(double lat, double lng, {bool notify = true}) {
    _latitude = lat;
    _longitude = lng;
    if (notify) notifyListeners();
  }

  void clearLocationError() {
    _locationError = null;
    _needsAppSettings = false;
    _needsLocationSettings = false;
    notifyListeners();
  }

  void clearSaveError() {
    _saveError = null;
    notifyListeners();
  }

  /// Checks whether [city] is inside our active service cities.
  bool checkServiceArea(String city) {
    final trimmed = city.trim();
    if (trimmed.isEmpty) {
      _isOutsideServiceArea = false;
      notifyListeners();
      return true;
    }
    final active = LocationService.instance.activeCities;
    final inArea = ClientAddressModel.isCityInServiceArea(trimmed, active);
    _isOutsideServiceArea = !inArea;
    notifyListeners();
    return inArea;
  }

  /// Lazily checks GPS & requests location permission ONLY when invoked by user action.
  /// Returns the fetched coordinates, or null if permission/GPS/network failed.
  Future<GeoPoint?> fetchCurrentLocation() async {
    if (_isLocating) return null;

    _isLocating = true;
    _locationError = null;
    _needsAppSettings = false;
    _needsLocationSettings = false;
    notifyListeners();

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _isLocating = false;
        _needsLocationSettings = true;
        _locationError =
            'Location services (GPS) are turned off. Enable GPS or enter your address manually.';
        notifyListeners();
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        _isLocating = false;
        _needsAppSettings = false;
        _locationError =
            'Location permission denied. You can still type your address manually or allow access.';
        notifyListeners();
        return null;
      }

      if (permission == LocationPermission.deniedForever) {
        _isLocating = false;
        _needsAppSettings = true;
        _locationError =
            'Location permission is permanently denied. Open Settings to enable it or enter your address manually.';
        notifyListeners();
        return null;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      _latitude = pos.latitude;
      _longitude = pos.longitude;
      _isLocating = false;
      notifyListeners();
      return GeoPoint(pos.latitude, pos.longitude);
    } on TimeoutException {
      _isLocating = false;
      _locationError =
          'Getting your location took too long. Check GPS/internet and retry, or enter the address manually.';
      notifyListeners();
      return null;
    } catch (e) {
      _isLocating = false;
      _locationError =
          'Could not get your current location. You can retry or enter your address manually.';
      notifyListeners();
      return null;
    }
  }

  Future<void> openSettings() async {
    if (_needsLocationSettings) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  /// Reverse-geocodes [lat],[lng] into area, city, and 6-digit PIN code.
  /// Never wipes manually typed fields when geocoding fails or times out.
  Future<ReverseGeocodeResult?> reverseGeocode(double lat, double lng) async {
    final token = ++_geocodeToken;
    _latitude = lat;
    _longitude = lng;
    _isGeocoding = true;
    _geocodeError = null;
    notifyListeners();

    try {
      final placemarks = await _geocoding
          .placemarkFromCoordinates(lat, lng)
          .timeout(const Duration(seconds: 8));

      if (token != _geocodeToken) return null; // Superseded by newer pan

      _isGeocoding = false;
      if (placemarks.isEmpty) {
        _geocodeError =
            'Could not detect address for this pin. Please enter your details manually.';
        notifyListeners();
        return null;
      }

      final p = placemarks.first;
      final areaCandidates = [
        p.subLocality,
        p.thoroughfare,
        p.subAdministrativeArea,
      ].where((e) => e != null && e.trim().isNotEmpty).cast<String>().toList();

      final rawCity = (p.locality?.trim().isNotEmpty ?? false)
          ? p.locality!.trim()
          : (p.subAdministrativeArea?.trim() ?? '');

      final rawPin = (p.postalCode ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final pin = rawPin.length == 6 ? rawPin : '';

      final buildingCandidate = (p.name != null &&
              p.name!.trim().isNotEmpty &&
              !p.name!.trim().contains('+') &&
              p.name!.trim() != p.street?.trim())
          ? p.name!.trim()
          : '';

      if (rawCity.isNotEmpty) {
        checkServiceArea(rawCity);
      }

      notifyListeners();
      return ReverseGeocodeResult(
        area: areaCandidates.isNotEmpty ? areaCandidates.first.trim() : '',
        city: rawCity,
        pincode: pin,
        building: buildingCandidate,
      );
    } on TimeoutException {
      if (token != _geocodeToken) return null;
      _isGeocoding = false;
      _geocodeError =
          'Map lookup is slow or offline. You can retry or edit the fields manually.';
      notifyListeners();
      return null;
    } catch (_) {
      if (token != _geocodeToken) return null;
      _isGeocoding = false;
      _geocodeError =
          'No internet or address lookup failed. Your typed details are kept safe.';
      notifyListeners();
      return null;
    }
  }

  /// Saves an address to `users/{uid}/addresses/{addressId}` with duplicate-tap lock.
  Future<ClientAddressModel?> saveAddress({
    required String uid,
    String existingId = '',
    required String label,
    required String flatNo,
    required String building,
    required String area,
    required String city,
    required String pincode,
    String? landmark,
    required bool isDefault,
    DateTime? existingCreatedAt,
  }) async {
    if (_isSaving) return null; // Duplicate-submission guard

    _saveError = null;
    final activeCities = LocationService.instance.activeCities;
    if (!ClientAddressModel.isCityInServiceArea(city, activeCities)) {
      _isOutsideServiceArea = true;
      _saveError = ClientAddressModel.outOfServiceAreaMessage;
      notifyListeners();
      return null;
    }

    _isSaving = true;
    notifyListeners();

    try {
      final address = ClientAddressModel(
        id: existingId,
        label: label.trim(),
        flatNo: flatNo.trim(),
        building: building.trim(),
        area: area.trim(),
        city: city.trim(),
        pincode: pincode.trim(),
        landmark: (landmark?.trim().isNotEmpty ?? false) ? landmark!.trim() : null,
        location: GeoPoint(_latitude, _longitude),
        isDefault: isDefault,
        createdAt: existingCreatedAt,
      );

      final saved = await _addressService
          .saveAddress(uid: uid, address: address)
          .timeout(const Duration(seconds: 15));

      _isSaving = false;
      notifyListeners();
      return saved;
    } on TimeoutException {
      _isSaving = false;
      _saveError =
          'Save timed out. Check your internet connection and tap Retry—your details are preserved.';
      notifyListeners();
      return null;
    } on FirebaseException catch (e) {
      _isSaving = false;
      if (e.code == 'permission-denied') {
        _saveError =
            'Permission denied while saving address. Please sign in again or check Firestore rules.';
      } else if (e.code == 'unavailable') {
        _saveError =
            'No internet connection. Your details are kept safe—please retry.';
      } else {
        _saveError = 'Could not save location (${e.code}). Please try again.';
      }
      notifyListeners();
      return null;
    } catch (_) {
      _isSaving = false;
      _saveError =
          'Could not save location. Check your connection and retry—your typed data is safe.';
      notifyListeners();
      return null;
    }
  }
}
