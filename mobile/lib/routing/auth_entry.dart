import 'package:flutter/material.dart';
import '../core/config/auth_config.dart';
import '../screens/onboarding/get_in_screen.dart';
import '../screens/onboarding/role_selection_screen.dart';

/// Returns the app's primary authentication entry screen according to [AuthConfig].
Widget authEntryScreen() =>
    AuthConfig.unifiedGetInFlow ? const GetInScreen() : const RoleSelectionScreen();
