import * as admin from 'firebase-admin';

/**
 * Formats a client's private address document into a trainer-visible full address string
 * once payment has been confirmed.
 */
export function formatExactWorkoutAddress(addr: admin.firestore.DocumentData): string {
  const flatNo = String(addr.flatNo || '').trim();
  const building = String(addr.building || '').trim();
  const area = String(addr.area || '').trim();
  const landmark = String(addr.landmark || '').trim();
  const city = String(addr.city || '').trim();
  const pincode = String(addr.pincode || '').trim();

  const parts = [
    flatNo,
    building,
    area,
    landmark ? `Near ${landmark}` : '',
    city,
  ].filter((part) => part.length > 0);

  const base = parts.join(', ');
  return pincode ? `${base} - ${pincode}` : base;
}

/**
 * Reveals the client's exact workout address onto the confirmed booking document
 * strictly after payment confirmation. Trainers can never read
 * `users/{uid}/addresses/{addressId}` directly.
 */
export async function revealWorkoutLocationAfterPayment(
  db: admin.firestore.Firestore,
  bookingId: string
): Promise<boolean> {
  if (!bookingId) return false;

  const bookingRef = db.collection('bookings').doc(bookingId);
  const bookingSnap = await bookingRef.get();
  if (!bookingSnap.exists) return false;

  const booking = bookingSnap.data() || {};
  const workoutLocation = booking.workoutLocation as Record<string, unknown> | undefined;
  const addressId =
    workoutLocation && typeof workoutLocation.addressId === 'string'
      ? workoutLocation.addressId.trim()
      : '';
  const clientId = typeof booking.clientId === 'string' ? booking.clientId.trim() : '';

  if (!addressId || !clientId) {
    return false;
  }

  // Idempotent guard: skip if exact address was already revealed.
  if (workoutLocation?.isExactShared === true && typeof booking.exactAddress === 'string' && booking.exactAddress.trim().length > 0) {
    return true;
  }

  const addressSnap = await db
    .collection('users')
    .doc(clientId)
    .collection('addresses')
    .doc(addressId)
    .get();

  let addr: admin.firestore.DocumentData | undefined = addressSnap.exists
    ? addressSnap.data()
    : undefined;

  // Fallback to existing owner-private `users/{uid}/settings/addresses` storage
  if (!addr) {
    const settingsSnap = await db
      .collection('users')
      .doc(clientId)
      .collection('settings')
      .doc('addresses')
      .get();
    const items = settingsSnap.data()?.items as Record<string, admin.firestore.DocumentData> | undefined;
    addr = items?.[addressId];
  }

  if (!addr) {
    return false;
  }
  const fullAddress = formatExactWorkoutAddress(addr);
  if (!fullAddress) {
    return false;
  }

  await bookingRef.update({
    'workoutLocation.isExactShared': true,
    'workoutLocation.flatNo': String(addr.flatNo || '').trim(),
    'workoutLocation.building': String(addr.building || '').trim(),
    'workoutLocation.area': String(addr.area || workoutLocation?.area || '').trim(),
    'workoutLocation.city': String(addr.city || workoutLocation?.city || '').trim(),
    'workoutLocation.pincode': String(addr.pincode || '').trim(),
    'workoutLocation.landmark': String(addr.landmark || '').trim(),
    'workoutLocation.location': addr.location || null,
    'workoutLocation.fullAddress': fullAddress,
    'workoutLocation.sharedAt': admin.firestore.FieldValue.serverTimestamp(),
    exactAddress: fullAddress,
    meetingLocation: fullAddress,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  return true;
}
