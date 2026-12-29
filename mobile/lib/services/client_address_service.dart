import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/constants/firestore_collections.dart';
import '../core/utils/stream_helpers.dart';
import '../shared/models/client_address_model.dart';

/// Firestore service managing private client workout addresses using the
/// existing owner-private `users/{uid}/settings/addresses` document so saving
/// works immediately without publishing new Firestore rules.
///
/// Privacy: `users/{uid}/settings/{settingId}` is restricted to owner (and
/// platform admin) — trainers and other clients can never read it.
class ClientAddressService {
  static final ClientAddressService _instance = ClientAddressService._internal();
  factory ClientAddressService() => _instance;
  static ClientAddressService get instance => _instance;
  ClientAddressService._internal();

  static const String _addressesDocId = 'addresses';

  FirebaseFirestore? _firestoreInstance;
  FirebaseFirestore get _firestore {
    _firestoreInstance ??= FirebaseFirestore.instance;
    return _firestoreInstance!;
  }

  DocumentReference<Map<String, dynamic>> _docRef(String uid) {
    return _firestore
        .collection(FirestoreCollections.users)
        .doc(uid)
        .collection(FirestoreCollections.userSettings)
        .doc(_addressesDocId);
  }

  List<ClientAddressModel> _parseAddressesDoc(Map<String, dynamic>? data) {
    if (data == null) return const [];
    final rawItems = data['items'];
    if (rawItems is! Map) return const [];

    final defaultId = (data['defaultAddressId'] ?? '').toString().trim();
    final list = <ClientAddressModel>[];

    rawItems.forEach((key, value) {
      if (value is Map) {
        final id = key.toString();
        final map = Map<String, dynamic>.from(value);
        final addr = ClientAddressModel.fromMap(map, id: id);
        list.add(addr.copyWith(isDefault: defaultId.isNotEmpty ? id == defaultId : addr.isDefault));
      }
    });

    final normalized = ClientAddressModel.normalizeSingleDefault(
      list,
      preferredDefaultId: defaultId,
    ).toList();

    normalized.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      final aTime = a.updatedAt ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.updatedAt ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return normalized;
  }

  /// Real-time stream of a client's saved addresses (default first, newest next).
  Stream<List<ClientAddressModel>> streamAddresses(String uid) {
    if (uid.trim().isEmpty) return replayValueStream(const []);
    try {
      final docRef = _docRef(uid);
      return createReplayBroadcastStream(() {
        return docRef.snapshots().map(
              (snap) => _parseAddressesDoc(snap.data()),
            );
      });
    } catch (_) {
      return replayValueStream(const []);
    }
  }

  /// One-shot fetch of all saved addresses for [uid].
  Future<List<ClientAddressModel>> getAddresses(String uid) async {
    if (uid.trim().isEmpty) return const [];
    final snap = await _docRef(uid).get();
    return _parseAddressesDoc(snap.data());
  }

  /// Returns the default address for [uid], or the first saved address, or null.
  Future<ClientAddressModel?> getDefaultAddress(String uid) async {
    final list = await getAddresses(uid);
    if (list.isEmpty) return null;
    return list.firstWhere((a) => a.isDefault, orElse: () => list.first);
  }

  /// Returns a specific saved address by [addressId], or the default address.
  Future<ClientAddressModel?> getAddressById(
    String uid,
    String addressId,
  ) async {
    final list = await getAddresses(uid);
    if (list.isEmpty) return null;
    final cleanId = addressId.trim();
    if (cleanId.isNotEmpty) {
      for (final item in list) {
        if (item.id == cleanId) return item;
      }
    }
    return list.firstWhere((a) => a.isDefault, orElse: () => list.first);
  }

  /// Creates or updates an address while atomically guaranteeing only one default address.
  Future<ClientAddressModel> saveAddress({
    required String uid,
    required ClientAddressModel address,
  }) async {
    if (uid.trim().isEmpty) {
      throw ArgumentError('User ID is required to save an address.');
    }

    final ref = _docRef(uid);
    final isNew = address.id.trim().isEmpty;
    final id = isNew
        ? 'addr_${DateTime.now().millisecondsSinceEpoch}'
        : address.id.trim();

    final saved = await _firestore.runTransaction<ClientAddressModel>((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data() ?? <String, dynamic>{};
      final rawItems = data['items'] is Map
          ? Map<String, dynamic>.from(data['items'] as Map)
          : <String, dynamic>{};

      final existingDefault = (data['defaultAddressId'] ?? '').toString().trim();
      final hasOtherDocs = rawItems.keys.any((k) => k != id);
      final shouldBeDefault = address.isDefault || !hasOtherDocs || existingDefault.isEmpty;

      String nextDefaultId = existingDefault;
      if (shouldBeDefault) {
        nextDefaultId = id;
      } else if (existingDefault == id && hasOtherDocs) {
        nextDefaultId = rawItems.keys.firstWhere((k) => k != id);
      }

      final now = DateTime.now();
      final result = address.copyWith(
        id: id,
        isDefault: nextDefaultId == id,
        createdAt: isNew ? (address.createdAt ?? now) : address.createdAt,
        updatedAt: now,
      );

      final entry = <String, dynamic>{
        'label': result.label.trim(),
        'flatNo': result.flatNo.trim(),
        'building': result.building.trim(),
        'area': result.area.trim(),
        'city': result.city.trim(),
        'pincode': result.pincode.trim(),
        'landmark': result.landmark?.trim() ?? '',
        'location': result.location,
        'isDefault': nextDefaultId == id,
        'createdAt': result.createdAt != null
            ? Timestamp.fromDate(result.createdAt!)
            : Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      };

      rawItems[id] = entry;
      // Keep stored isDefault flags consistent across all entries
      rawItems.forEach((key, value) {
        if (value is Map) {
          final updated = Map<String, dynamic>.from(value);
          updated['isDefault'] = key == nextDefaultId;
          rawItems[key] = updated;
        }
      });

      tx.set(ref, {
        'items': rawItems,
        'defaultAddressId': nextDefaultId,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return result;
    });

    if (saved.isDefault) {
      await _syncDefaultAddressToPaidBookings(uid: uid, address: saved);
    }
    return saved;
  }

  /// Syncs an updated default workout address ONLY to already-paid (`CONFIRMED`)
  /// bookings where exact address sharing is already active.
  Future<void> _syncDefaultAddressToPaidBookings({
    required String uid,
    required ClientAddressModel address,
  }) async {
    try {
      final snap = await _firestore
          .collection(FirestoreCollections.bookings)
          .where('clientId', isEqualTo: uid)
          .where('status', isEqualTo: 'CONFIRMED')
          .get();
      if (snap.docs.isEmpty) return;
      final batch = _firestore.batch();
      final publicMap = address.toPublicBookingMap();
      for (final d in snap.docs) {
        final data = d.data();
        if (data['workoutLocation'] is Map) {
          final existing = Map<String, dynamic>.from(data['workoutLocation'] as Map);
          final shared = existing['isExactShared'] == true;
          batch.update(d.reference, {
            'workoutLocation': {
              ...publicMap,
              'isExactShared': shared,
              if (shared) 'fullAddress': address.fullAddress,
            },
            if (shared) 'exactAddress': address.fullAddress,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }
      await batch.commit();
    } catch (_) {
      // Best-effort propagation
    }
  }

  /// Atomically sets [addressId] as the sole default address.
  Future<void> setDefaultAddress({
    required String uid,
    required String addressId,
  }) async {
    if (uid.trim().isEmpty || addressId.trim().isEmpty) return;
    final ref = _docRef(uid);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (data == null || data['items'] is! Map) return;

      final rawItems = Map<String, dynamic>.from(data['items'] as Map);
      if (!rawItems.containsKey(addressId)) return;

      rawItems.forEach((key, value) {
        if (value is Map) {
          final updated = Map<String, dynamic>.from(value);
          updated['isDefault'] = key == addressId;
          rawItems[key] = updated;
        }
      });

      tx.set(ref, {
        'items': rawItems,
        'defaultAddressId': addressId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    final updatedDefault = await getDefaultAddress(uid);
    if (updatedDefault != null) {
      await _syncDefaultAddressToPaidBookings(uid: uid, address: updatedDefault);
    }
  }

  /// Atomically deletes [addressId]. If it was the default, promotes another address.
  Future<void> deleteAddress({
    required String uid,
    required String addressId,
  }) async {
    if (uid.trim().isEmpty || addressId.trim().isEmpty) return;
    final ref = _docRef(uid);

    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (data == null || data['items'] is! Map) return;

      final rawItems = Map<String, dynamic>.from(data['items'] as Map);
      if (!rawItems.containsKey(addressId)) return;
      rawItems.remove(addressId);

      String nextDefaultId = (data['defaultAddressId'] ?? '').toString().trim();
      if (nextDefaultId == addressId || !rawItems.containsKey(nextDefaultId)) {
        nextDefaultId = rawItems.isNotEmpty ? rawItems.keys.first : '';
      }

      rawItems.forEach((key, value) {
        if (value is Map) {
          final updated = Map<String, dynamic>.from(value);
          updated['isDefault'] = key == nextDefaultId;
          rawItems[key] = updated;
        }
      });

      tx.set(ref, {
        'items': rawItems,
        'defaultAddressId': nextDefaultId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
