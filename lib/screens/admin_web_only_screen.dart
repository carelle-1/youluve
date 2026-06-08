import 'package:flutter/material.dart';

import 'admin_screen.dart';

/// Écran d'administration mobile
/// Ce fichierredirecte vers l'écran admin mobile (admin_screen.dart)
/// au lieu d'ouvrir la version web
class AdminWebOnlyScreen extends StatelessWidget {
  const AdminWebOnlyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Rediriger directement vers l'écran admin mobile
    return AdminScreen();
  }
}
