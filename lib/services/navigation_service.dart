// / lib/services/navigation_service.dart

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:frontend/screens/admin_screen.dart';

import 'auth_service.dart';

import '../screens/home_screen.dart';

import '../screens/encadreur_screen.dart';

class NavigationService {
  static Future<void> redirectBasedOnRole(BuildContext context) async {
    final userData = await ApiService.getUserData();

    if (userData == null) {
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);

      return;
    }

    final role = (userData['role'] ?? '').toString().trim().toLowerCase();

    switch (role) {
      case 'admin':
      case 'super_admin':
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => AdminScreen(),
          ),
        );

        break;

      case 'encadreur':
        Navigator.pushReplacement(
          context,

          MaterialPageRoute(builder: (context) => EncadreurScreen()),
        );

        break;

      default:
        Navigator.pushReplacement(
          context,

          MaterialPageRoute(builder: (context) => HomeScreen()),
        );
    }
  }

  static Future<void> checkAuthentication(BuildContext context) async {
    final isLoggedIn = await AuthService.isLoggedIn();

    if (isLoggedIn) {
      await redirectBasedOnRole(context);
    } else {
      Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
    }
  }
}
