/// Central authentication mode switches for TRAIN Z.
///
/// Flip [unifiedGetInFlow] to `false` to restore the separate
/// Role Selection -> Sign Up / Log In screens.
/// Flip [googleOnlyMode] to `false` to also restore Email & Password fields.
/// Flip [onlinePaymentsEnabled] to `true` once Razorpay + server verification are live.
abstract final class AuthConfig {
  static const bool googleOnlyMode = false;
  static const bool unifiedGetInFlow = true;
  static const bool onlinePaymentsEnabled = false;
}
