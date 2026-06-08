import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

/// Service de gestion de session persistante
/// Gère la connexion automatique de l'utilisateur même après fermeture de l'app
/// Similaire à Facebook - l'utilisateur reste connecté jusqu'à déconnexion explicite
class SessionService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  // Clés pour SharedPreferences
  static const String _keyIsLoggedIn = 'is_logged_in';
  static const String _keyLastLoginTime = 'last_login_time';
  static const String _keySessionUid = 'session_uid';

  // Listener pour les changements d'état de session
  static final StreamController<SessionState> _sessionController =
      StreamController<SessionState>.broadcast();

  static Stream<SessionState> get sessionStream => _sessionController.stream;

  // État actuel de la session
  static SessionState _currentState = SessionState.unknown;
  static SessionState get currentState => _currentState;

  /// Initialise la persistance Firebase Auth pour maintenir la session
  /// Cette méthode doit être appelée au démarrage de l'application
  static Future<void> initialize() async {
    try {
      // setPersistence is supported only on web.
      if (kIsWeb) {
        await _auth.setPersistence(Persistence.LOCAL);
        debugPrint('[SessionService] Persistance Firebase configuree: LOCAL');
      }
    } catch (e) {
      debugPrint('[SessionService] Erreur configuration persistance: $e');
    }
  }

  /// Vérifie et restaure la session au démarrage de l'application
  /// Retourne true si une session valide existe
  static Future<SessionRestoreResult> restoreSession() async {
    try {
      // Vérifier d'abord si on a des données de session sauvegardées
      final prefs = await SharedPreferences.getInstance();
      final wasLoggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;
      final savedUid = prefs.getString(_keySessionUid);

      debugPrint(
        '[SessionService] wasLoggedIn: $wasLoggedIn, savedUid: $savedUid',
      );

      // Obtenir l'utilisateur courant Firebase (peut être null si pas de session)
      var currentUser = _auth.currentUser;

      // Si Firebase n'a pas d'utilisateur mais qu'on a une session locale,
      // essayer de rafraîchir pour voir si on peut restaurer
      if (currentUser == null && wasLoggedIn && savedUid != null) {
        debugPrint(
          '[SessionService] Tentative de restauration via SharedPreferences',
        );
        // Les données locales sont presentes, mais Firebase n'a pas l'utilisateur
        // Cela peut se produire si l'app a été tuée
        // On garde les infos locales et on essaie de continuer
      }

      if (currentUser != null) {
        // Session Firebase existe - restaurer la session
        debugPrint(
          '[SessionService] Utilisateur Firebase détecté: ${currentUser.uid}',
        );

        // Tenter de rafraîchir le token pour s'assurer qu'il est valide
        try {
          await currentUser.getIdToken(true).timeout(Duration(seconds: 2));
        } catch (e) {
          debugPrint('[SessionService] Erreur rafraîchissement token: $e');
          // Le token n'a pas pu être rafraîchi, mais on garde la session
        }

        // Sauvegarder les infos de session
        await _saveSessionInfo(currentUser.uid);

        _currentState = SessionState.authenticated;
        _sessionController.add(SessionState.authenticated);

        return SessionRestoreResult(
          success: true,
          userId: currentUser.uid,
          isNewLogin: false,
        );
      } else if (wasLoggedIn && savedUid != null) {
        // Session locale existe - on la restaure
        debugPrint('[SessionService] Restauration session locale: $savedUid');

        // Tenter une connexion silencieuse via Firebase
        // La persistance LOCAL devrait restaurer automatiquement

        // Attendre un peu pour Firebase
        await Future.delayed(Duration(milliseconds: 500));

        final userAfterWait = _auth.currentUser;
        if (userAfterWait != null) {
          await _saveSessionInfo(userAfterWait.uid);
          _currentState = SessionState.authenticated;
          _sessionController.add(SessionState.authenticated);

          return SessionRestoreResult(
            success: true,
            userId: userAfterWait.uid,
            isNewLogin: false,
          );
        }

        // Si Firebase n'a pas restauré, on garde quand même la session locale
        _currentState = SessionState.authenticated;
        _sessionController.add(SessionState.authenticated);

        return SessionRestoreResult(
          success: true,
          userId: savedUid,
          isNewLogin: false,
        );
      }

      // Pas de session du tout
      _currentState = SessionState.unauthenticated;
      _sessionController.add(SessionState.unauthenticated);

      return SessionRestoreResult(
        success: false,
        userId: null,
        isNewLogin: false,
      );
    } catch (e) {
      debugPrint('[SessionService] Erreur restauration session: $e');
      _currentState = SessionState.error;
      _sessionController.add(SessionState.error);

      return SessionRestoreResult(success: false, error: e.toString());
    }
  }

  /// Sauvegarde les informations de session locale
  static Future<void> _saveSessionInfo(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyIsLoggedIn, true);
      await prefs.setString(_keySessionUid, uid);
      await prefs.setInt(
        _keyLastLoginTime,
        DateTime.now().millisecondsSinceEpoch,
      );
      debugPrint('[SessionService] Infos session sauvegardées pour: $uid');
    } catch (e) {
      debugPrint('[SessionService] Erreur sauvegarde session: $e');
    }
  }

  /// Efface les données de session locale
  static Future<void> clearLocalSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyIsLoggedIn);
      await prefs.remove(_keyLastLoginTime);
      await prefs.remove(_keySessionUid);
      debugPrint('[SessionService] Données session locale effacées');
    } catch (e) {
      debugPrint('[SessionService] Erreur effacement session: $e');
    }
  }

  /// Marque le début d'une nouvelle session après connexion
  static Future<void> startSession(String uid) async {
    await _saveSessionInfo(uid);
    _currentState = SessionState.authenticated;
    _sessionController.add(SessionState.authenticated);
    debugPrint('[SessionService] Session démarrée pour: $uid');
  }

  /// Termine la session (déconnexion)
  static Future<void> endSession() async {
    await clearLocalSession();
    _currentState = SessionState.unauthenticated;
    _sessionController.add(SessionState.unauthenticated);
    debugPrint('[SessionService] Session terminée');
  }

  /// Vérifie si l'utilisateur est actuellement connecté
  static Future<bool> isSessionValid() async {
    try {
      final user = _auth.currentUser;
      final prefs = await SharedPreferences.getInstance();
      final wasLoggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;
      if (user == null) {
        // Vérifier les données locales
        return wasLoggedIn;
      }

      // Forcer le rafraîchissement du token pour vérifier la validité
      // Cela permet de rester connecté même après expiration du token
      try {
        final tokenResult = await user.getIdTokenResult(true);
        if (tokenResult != null) {
          return true;
        }
      } catch (e) {
        debugPrint(
          '[SessionService] Rafraîchissement token échoué, session conservée: $e',
        );
        return wasLoggedIn;
      }

      return true;
    } catch (e) {
      debugPrint('[SessionService] Erreur validation session: $e');
      return false;
    }
  }

  /// Retourne l'ID de l'utilisateur courant s'il est connecté
  static String? getCurrentUserId() {
    return _auth.currentUser?.uid;
  }

  /// Retourne l'utilisateur Firebase courant
  static User? getCurrentUser() {
    return _auth.currentUser;
  }

  /// Configure un listener pour les changements d'état d'authentification
  static void setupAuthListener() {
    _auth.authStateChanges().listen((User? user) {
      if (user != null) {
        debugPrint(
          '[SessionService] Auth state changed: utilisateur connecté - ${user.uid}',
        );
        _currentState = SessionState.authenticated;
        _sessionController.add(SessionState.authenticated);
      } else {
        debugPrint(
          '[SessionService] Auth state changed: utilisateur déconnecté',
        );
        // Si on reçoit un état déconnecté alors qu'on était connecté,
        // vérifier si c'est une déconnexion intentionnelle ou un problème
        _checkAndHandleLogout();
      }
    });
  }

  /// Vérifie et gère la déconnexion
  static Future<void> _checkAndHandleLogout() async {
    final prefs = await SharedPreferences.getInstance();
    final wasLoggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;

    if (wasLoggedIn && _auth.currentUser == null) {
      // Ne pas effacer automatiquement la session locale ici:
      // au lancement, Firebase peut emettre temporairement "null"
      // avant de restaurer la session persistante.
      debugPrint(
        '[SessionService] Etat deconnexion transitoire detecte: session locale conservee',
      );
      _currentState = SessionState.authenticated;
      _sessionController.add(SessionState.authenticated);
    }
  }

  /// Rafraîchit le token d'authentification
  static Future<bool> refreshToken() async {
    try {
      final user = _auth.currentUser;
      if (user == null) return false;

      final token = await user.getIdToken(true);
      return token != null && token.isNotEmpty;
    } catch (e) {
      debugPrint('[SessionService] Erreur rafraîchissement token: $e');
      return false;
    }
  }

  /// Ferme le stream controller
  static void dispose() {
    _sessionController.close();
  }
}

/// État de la session
enum SessionState {
  unknown,
  authenticated,
  unauthenticated,
  sessionLost,
  error,
}

/// Résultat de la restauration de session
class SessionRestoreResult {
  final bool success;
  final String? userId;
  final bool isNewLogin;
  final String? error;

  SessionRestoreResult({
    required this.success,
    this.userId,
    this.isNewLogin = false,
    this.error,
  });
}
