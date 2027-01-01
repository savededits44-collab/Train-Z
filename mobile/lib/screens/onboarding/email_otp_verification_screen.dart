import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../services/auth_service.dart';
import '../../services/email_otp_service.dart';
import '../../widgets/app_widgets.dart';

/// Passwordless 6-digit Email OTP verification screen for TRAIN Z.
/// Authenticates via `FirebaseAuth.instance.signInWithCustomToken()` and routes
/// through the existing `UnifiedAuthResolver` flow so Google Sign-In and
/// Email OTP share the exact same Firebase session and UID.
class EmailOtpVerificationScreen extends StatefulWidget {
  final String email;
  final int initialCooldownSeconds;
  final String purpose;

  const EmailOtpVerificationScreen({
    super.key,
    required this.email,
    this.initialCooldownSeconds = 60,
    this.purpose = 'auto',
  });

  @override
  State<EmailOtpVerificationScreen> createState() =>
      _EmailOtpVerificationScreenState();
}

class _EmailOtpVerificationScreenState
    extends State<EmailOtpVerificationScreen> {
  static const int _otpLength = 6;

  final List<TextEditingController> _controllers =
      List.generate(_otpLength, (_) => TextEditingController());
  final List<FocusNode> _focusNodes =
      List.generate(_otpLength, (_) => FocusNode());

  Timer? _cooldownTimer;
  late int _secondsLeft;
  bool _isVerifying = false;
  bool _isResending = false;
  String? _errorMessage;
  String? _infoMessage;

  @override
  void initState() {
    super.initState();
    _secondsLeft = widget.initialCooldownSeconds.clamp(0, 600);
    _startCooldown();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes.first.requestFocus();
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    if (_secondsLeft <= 0) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  String get _otpValue => _controllers.map((c) => c.text.trim()).join();

  void _applyPastedCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return;
    for (int i = 0; i < _otpLength; i++) {
      _controllers[i].text = i < digits.length ? digits[i] : '';
    }
    final nextFocus = digits.length.clamp(0, _otpLength - 1);
    _focusNodes[nextFocus].requestFocus();
    if (digits.length >= _otpLength) {
      _focusNodes.last.unfocus();
      setState(() {});
      _handleVerify();
    } else {
      setState(() {});
    }
  }

  Future<void> _handleVerify() async {
    if (_isVerifying) return;
    final code = _otpValue;
    if (code.length != _otpLength) {
      setState(() => _errorMessage = 'Please enter all 6 digits.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isVerifying = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final resolution = await AuthService().verifyEmailOtpAndSignIn(
        email: widget.email,
        otp: code,
        purpose: widget.purpose,
      );
      if (!mounted) return;
      Navigator.of(context).pop(resolution);
    } on EmailOtpException catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMessage = e.toString().replaceAll('AuthException: ', '');
      });
    }
  }

  Future<void> _handleResend() async {
    if (_isResending || _secondsLeft > 0) return;
    setState(() {
      _isResending = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final res = await EmailOtpService.instance.sendOtp(
        email: widget.email,
        purpose: widget.purpose,
      );
      if (!mounted) return;
      for (final c in _controllers) {
        c.clear();
      }
      _focusNodes.first.requestFocus();
      setState(() {
        _isResending = false;
        _secondsLeft = res.resendCooldownSeconds;
        _infoMessage = 'A new 6-digit verification code has been sent.';
      });
      _startCooldown();
    } on EmailOtpException catch (e) {
      if (!mounted) return;
      setState(() {
        _isResending = false;
        _errorMessage = e.message;
        if (e.retryAfterSeconds != null && e.retryAfterSeconds! > 0) {
          _secondsLeft = e.retryAfterSeconds!;
          _startCooldown();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isResending = false;
        _errorMessage = 'Could not resend code. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canResend = _secondsLeft == 0 && !_isResending;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: kDark),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Verify your email',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: kDark,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'We sent a 6-digit login code to',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 14,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.email,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Change email',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: kDark,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              AutofillGroup(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(_otpLength, (i) {
                    return SizedBox(
                      width: 48,
                      height: 56,
                      child: KeyboardListener(
                        focusNode: FocusNode(),
                        onKeyEvent: (event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.backspace &&
                              _controllers[i].text.isEmpty &&
                              i > 0) {
                            _focusNodes[i - 1].requestFocus();
                          }
                        },
                        child: TextField(
                          controller: _controllers[i],
                          focusNode: _focusNodes[i],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          maxLength: _otpLength, // allows pasting full code
                          autofillHints: i == 0
                              ? const [AutofillHints.oneTimeCode]
                              : null,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            filled: true,
                            fillColor: const Color(0xFFF5F6F8),
                            contentPadding: EdgeInsets.zero,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: _errorMessage != null
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFFE5E7EB),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(
                                color: kDark,
                                width: 1.6,
                              ),
                            ),
                          ),
                          onChanged: (val) {
                            if (val.length > 1) {
                              _applyPastedCode(val);
                              return;
                            }
                            setState(() => _errorMessage = null);
                            if (val.isNotEmpty && i < _otpLength - 1) {
                              _focusNodes[i + 1].requestFocus();
                            } else if (val.isNotEmpty && i == _otpLength - 1) {
                              _focusNodes[i].unfocus();
                              if (_otpValue.length == _otpLength) {
                                _handleVerify();
                              }
                            }
                          },
                        ),
                      ),
                    );
                  }),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(Iconsax.warning_2, size: 16, color: Color(0xFFDC2626)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12.5,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (_infoMessage != null) ...[
                const SizedBox(height: 14),
                Text(
                  _infoMessage!,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 12.5,
                    color: Color(0xFF15803D),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isVerifying ? null : _handleVerify,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kDark,
                    foregroundColor: kLime,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isVerifying
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: kLime,
                          ),
                        )
                      : const Text(
                          'Verify and Continue',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: canResend
                    ? TextButton(
                        onPressed: _handleResend,
                        child: const Text(
                          'Resend OTP',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                      )
                    : Text(
                        _isResending
                            ? 'Sending new code...'
                            : 'Resend code in ${_secondsLeft}s',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 13,
                          color: Color(0xFF6B7280),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
