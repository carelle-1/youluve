import 'theme/app_colors.dart';

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

import 'dart:math' as math;

import 'services/theme_service.dart';
import 'services/auth_service.dart';
import 'services/session_service.dart';
import 'services/firebase_service.dart';
import 'services/local_notification_service.dart';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'screens/home_screen.dart';
import 'screens/admin_screen.dart';
import 'screens/register_screen.dart';
import 'screens/user_home_screen.dart';
import 'screens/user_questions_form_screen.dart';
import 'screens/encadreur_screen.dart';
import 'screens/login_screen.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseService.initialize();
  await LocalNotificationService.init();
  await FirebaseService.handleIncomingMessage(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeService.loadFromPrefs();

  // Afficher l'UI rapidement puis initialiser les services en arriere-plan.
  runApp(LoveCheckApp());
  unawaited(_bootstrapServices());
}

Future<void> _bootstrapServices() async {
  try {
    await FirebaseService.initialize();
    await _activateFirebaseAppCheck();

    // Initialiser le service de session APRES Firebase
    await SessionService.initialize();

    // Configurer le listener d'etat d'authentification
    SessionService.setupAuthListener();

    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Initialiser le service de notification locale
    await LocalNotificationService.init();
    debugPrint('[MAIN] Service de notification initialise');

    await FirebaseService.configureForLoggedInUser(
      onNotificationTap: (payload) {
        final nav = appNavigatorKey.currentState;
        if (nav == null) return;
        nav.pushNamedAndRemoveUntil('/home', (route) => false);
      },
    );
  } catch (e) {
    debugPrint('[MAIN] Erreur initialization: $e');
    // Initialiser le service de session meme en cas d'erreur
    try {
      await SessionService.initialize();
      SessionService.setupAuthListener();
    } catch (_) {}
  }
}

Future<void> _activateFirebaseAppCheck() async {
  try {
    if (kDebugMode) {
      await FirebaseAppCheck.instance.activate(
        androidProvider: AndroidProvider.debug,
        appleProvider: AppleProvider.debug,
      );
      debugPrint('[MAIN] Firebase App Check active (debug provider)');
      return;
    }

    await FirebaseAppCheck.instance.activate(
      androidProvider: AndroidProvider.playIntegrity,
      appleProvider: AppleProvider.appAttest,
    );
    debugPrint('[MAIN] Firebase App Check active (production provider)');
  } catch (e) {
    // App Check should not block startup; Firestore/Auth can still run based on backend settings.
    debugPrint('[MAIN] Firebase App Check non active: $e');
  }
}

class LoveCheckApp extends StatelessWidget {
  LoveCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return _AppSessionGuard();
  }
}

class _AppSessionGuard extends StatefulWidget {
  const _AppSessionGuard();

  @override
  State<_AppSessionGuard> createState() => _AppSessionGuardState();
}

class _AppSessionGuardState extends State<_AppSessionGuard>
    with WidgetsBindingObserver {
  // Timeout d'inactivité désactivé pour maintenir la session indéfiniment
  // Pour reactiver, mettre une Duration (ex: Duration(minutes: 30))
  static const Duration? _idleTimeout = null;
  final GlobalKey<NavigatorState> _navKey = appNavigatorKey;
  late final _RouteTracker _routeTracker;
  Timer? _idleTimer;
  DateTime _lastActivity = DateTime.now();
  String _currentRouteName = '/splash';
  bool _handlingTimeout = false;

  bool get _isPublicRoute =>
      _currentRouteName == '/' ||
      _currentRouteName == '/login' ||
      _currentRouteName == '/register' ||
      _currentRouteName == '/splash';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _routeTracker = _RouteTracker((route) {
      _currentRouteName = route;
      if (_isPublicRoute) {
        _idleTimer?.cancel();
      } else {
        _markActivity();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Gestion du cycle de vie désactivée pour éviter la déconnexion
    // L'utilisateur reste connecté même en arrière-plan
  }

  void _markActivity() {
    _lastActivity = DateTime.now();
    _restartIdleTimer();
  }

  void _restartIdleTimer() {
    // Timer d'inactivité désactivé
    // L'utilisateur reste connecté indéfiniment sans manipulation
  }

  void _checkInactivityNow() {
    // Vérification d'inactivité désactivée
  }

  Future<void> _handleSessionTimeout() async {
    if (_handlingTimeout) return;
    if (_isPublicRoute) return;
    _handlingTimeout = true;
    try {
      final loggedIn = await AuthService.isLoggedIn();
      if (!loggedIn) return;
      await AuthService.logout();
      final nav = _navKey.currentState;
      if (nav == null) return;
      nav.pushNamedAndRemoveUntil('/', (route) => false);
    } catch (_) {
      // best-effort logout on timeout
    } finally {
      _idleTimer?.cancel();
      _handlingTimeout = false;
      _lastActivity = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeData>(
      valueListenable: ThemeService.themeNotifier,
      builder: (context, theme, _) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {},
          onPointerMove: (_) {},
          onPointerSignal: (_) {},
          child: MaterialApp(
            navigatorKey: _navKey,
            navigatorObservers: [_routeTracker],
            title: 'Love Check',
            debugShowCheckedModeBanner: false,
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: [
              Locale('fr', 'FR'),
              Locale('fr', 'CM'),
              Locale('fr', 'SN'),
              Locale('fr', 'CI'),
              Locale('fr', 'BJ'),
              Locale('fr', 'TG'),
              Locale('fr', 'NE'),
              Locale('en', 'US'),
            ],
            locale: Locale('fr', 'FR'),
            localeResolutionCallback: (locale, supportedLocales) {
              // Prioriser le français
              if (locale != null && locale.languageCode == 'fr') {
                return Locale('fr', 'FR');
              }
              // Retourner par défaut le français
              return Locale('fr', 'FR');
            },
            theme: theme,
            routes: {
              '/': (context) => AccueilPage(),
              '/login': (context) => LoginScreen(),
              '/register': (context) => RegisterScreen(),
              '/home': (context) => HomeScreen(),
              '/user-questions': (context) => UserQuestionsFormScreen(),
              '/admin': (context) => AdminScreen(),
              '/admin-mobile': (context) => AdminScreen(),
              '/encadreur': (context) => EncadreurScreen(),
              '/splash': (context) =>
                  SplashScreen(onSessionRestored: _onSessionRestored),
            },
            onGenerateRoute: (settings) {
              if (settings.name == '/user-home') {
                final args = (settings.arguments as Map?) ?? {};
                final initialIndex = args['initialIndex'] is int
                    ? args['initialIndex'] as int
                    : 0;
                return MaterialPageRoute(
                  builder: (_) => UserHomeScreen(initialIndex: initialIndex),
                );
              }
              return null;
            },
            initialRoute: '/splash',
          ),
        );
      },
    );
  }

  void _onSessionRestored(String redirectRoute) {
    _currentRouteName = redirectRoute;
    _navKey.currentState?.pushReplacementNamed(redirectRoute);
  }
}

class _RouteTracker extends NavigatorObserver {
  _RouteTracker(this.onRouteChanged);

  final void Function(String routeName) onRouteChanged;

  void _emit(Route<dynamic>? route) {
    final name = route?.settings.name ?? '';
    if (name.isNotEmpty) onRouteChanged(name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _emit(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _emit(previousRoute);
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _emit(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

// Splash Screen qui vérifie la session
class SplashScreen extends StatefulWidget {
  final Function(String) onSessionRestored;

  const SplashScreen({super.key, required this.onSessionRestored});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    try {
      // Important: s'assurer que Firebase est prêt avant toute lecture de session.
      // Sans cela, certains appareils renvoient un état non connecté au démarrage.
      await FirebaseService.initialize().timeout(
        Duration(seconds: 8),
        onTimeout: () {},
      );
      await SessionService.initialize();

      final result = await SessionService.restoreSession().timeout(
        Duration(seconds: 8),
        onTimeout: () => SessionRestoreResult(
          success: false,
          error: 'restore_session_timeout',
        ),
      );

      if (result.success && result.userId != null) {
        // 1) Cache local d'abord (quasi instantane).
        String? role = await _readCachedRole();

        // 2) Sinon, profil reseau borne par timeout court.
        if (role == null) {
          final profile = await AuthService.getProfile().timeout(
            Duration(seconds: 2),
            onTimeout: () => {'success': false, 'error': 'get_profile_timeout'},
          );
          if (profile['success'] == true &&
              profile['data'] is Map<String, dynamic>) {
            final userData = profile['data'] as Map<String, dynamic>;
            role = (userData['role'] ?? '').toString().trim().toLowerCase();
          }
        }

        final redirectRoute = _routeFromRole(role);
        debugPrint(
          '[SplashScreen] Session restauree, redirection vers: $redirectRoute',
        );
        widget.onSessionRestored(redirectRoute);
        return;
      }

      debugPrint('[SplashScreen] Pas de session a restaurer');
      widget.onSessionRestored('/');
    } catch (e) {
      debugPrint('[SplashScreen] Erreur restauration session: $e');
      widget.onSessionRestored('/');
    }
  }

  Future<String?> _readCachedRole() async {
    try {
      final cached = await ApiService.getUserData().timeout(
        Duration(milliseconds: 700),
        onTimeout: () => null,
      );
      if (cached == null || cached.isEmpty) return null;
      return (cached['role'] ?? '').toString().trim().toLowerCase();
    } catch (_) {
      return null;
    }
  }

  String _routeFromRole(String? role) {
    if (role == 'admin' || role == 'super_admin') return '/admin';
    if (role == 'encadreur') return '/encadreur';
    return '/home';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE0006C), Color(0xFFFF7FB8)],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                'assets/icon/logo_white.png',
                width: 120,
                height: 120,
                fit: BoxFit.contain,
              ),
              SizedBox(height: 24),
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
              SizedBox(height: 16),
              Text(
                'Connexion en cours...',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccueilPage extends StatefulWidget {
  AccueilPage({super.key});

  @override
  State<AccueilPage> createState() => _AccueilPageState();
}

class _AccueilPageState extends State<AccueilPage> {
  final math.Random _random = math.Random();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _forgotPasswordEmailController =
      TextEditingController();
  bool _isSubmitting = false;
  bool _obscurePassword = true;

  // Animation simple sans trop de charge
  bool _showBackgroundAnimation = false;

  @override
  void initState() {
    super.initState();
    // Demarrer l'animation de fond apres un delai
    Future.delayed(Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _showBackgroundAnimation = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _passwordController.dispose();
    _forgotPasswordEmailController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    final firstName = _firstNameController.text.trim();
    final password = _passwordController.text;
    if (firstName.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Veuillez remplir le prénom et le mot de passe.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      final result = await AuthService.loginWithFirstName(
        firstName: firstName,
        password: password,
      );
      if (!mounted) return;
      if (result['success'] == true) {
        final data = result['data'];
        final user = data is Map<String, dynamic>
            ? data['user'] as Map<String, dynamic>?
            : null;
        final role = (user?['role'] ?? '').toString().trim().toLowerCase();
        if (role == 'admin' || role == 'super_admin') {
          Navigator.pushReplacementNamed(context, '/admin');
        } else if (role == 'encadreur') {
          Navigator.pushReplacementNamed(context, '/encadreur');
        } else {
          Navigator.pushReplacementNamed(context, '/home');
        }
      } else {
        final error = result['error'];
        final msg = error is Map && error['detail'] != null
            ? error['detail'].toString()
            : 'Échec de connexion.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    _forgotPasswordEmailController.text = '';
    final email = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  _forgotPasswordEmailController.text.trim(),
                );
              },
              child: Text('Envoyer'),
            ),
          ],
        );
      },
    );

    if (!mounted || email == null || email.isEmpty) return;

    final result = await AuthService.sendPasswordReset(identifier: email);
    if (!mounted) return;

    if (result['success'] == true) {
      final sentTo = (result['email'] ?? '').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Lien envoyé à $sentTo. Vérifiez aussi vos spams/indésirables.',
          ),
          backgroundColor: Colors.green,
        ),
      );
      return;
    }

    final error = result['error'];
    final msg = error is Map && error['detail'] != null
        ? error['detail'].toString()
        : 'Impossible d\'envoyer le lien de réinitialisation.';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    final topHeight = height * 0.52;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            height: topHeight,
            width: double.infinity,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFE0006C), Color(0xFFFF7FB8)],
              ),
              borderRadius: BorderRadius.circular(36),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 16,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/icon/logo_white.png',
                    width: 150,
                    height: 150,
                    fit: BoxFit.contain,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Testez votre Compatibilité\namoureuse',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      color: Colors.white,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: BouncingScrollPhysics(),
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Column(
                  children: [
                    Text(
                      'Bienvenue',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFE0006C),
                      ),
                    ),
                    SizedBox(height: 16),
                    _buildInputField(
                      iconAsset: 'assets/icon/user.png',
                      hint: 'Pseudo',
                      controller: _firstNameController,
                      keyboardType: TextInputType.name,
                    ),
                    SizedBox(height: 14),
                    _buildInputField(
                      iconAsset: 'assets/icon/login.png',
                      hint: 'Mot de passe',
                      obscure: _obscurePassword,
                      onToggleObscure: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                      controller: _passwordController,
                      keyboardType: TextInputType.visiblePassword,
                    ),
                    SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        color: Color(0xFFE0006C),
                        boxShadow: [
                          BoxShadow(
                            color: Color(0xFFE0006C).withOpacity(0.25),
                            blurRadius: 10,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _handleLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          shadowColor: Colors.transparent,
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                          ),
                        ),
                        child: _isSubmitting
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Text(
                                'Connexion',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pushNamed(context, '/register');
                      },
                      child: Text(
                        'Créer un compte',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFFE0006C),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputField({
    String? iconAsset,
    IconData? icon,
    required String hint,
    bool obscure = false,
    VoidCallback? onToggleObscure,
    TextEditingController? controller,
    TextInputType? keyboardType,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Color(0xFFF2B3C9), width: 2),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Color(0xFFE0006C),
              shape: BoxShape.circle,
            ),
            child: iconAsset != null
                ? Padding(
                    padding: EdgeInsets.all(10),
                    child: Image.asset(
                      iconAsset,
                      color: Colors.white,
                      fit: BoxFit.contain,
                    ),
                  )
                : Icon(icon ?? Icons.circle, color: Colors.white, size: 22),
          ),
          SizedBox(width: 12),
          Expanded(
            child: TextField(
              obscureText: obscure,
              controller: controller,
              keyboardType: keyboardType,
              autocorrect: !obscure,
              enableSuggestions: !obscure,
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                fillColor: Colors.transparent,
                hintText: hint,
                hintStyle: TextStyle(color: Colors.grey[500]),
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (onToggleObscure != null)
            IconButton(
              onPressed: onToggleObscure,
              tooltip: obscure
                  ? 'Afficher le mot de passe'
                  : 'Masquer le mot de passe',
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(width: 40, height: 40),
              icon: Icon(
                obscure ? Icons.visibility : Icons.visibility_off,
                color: Color(0xFFE0006C),
                size: 22,
              ),
            ),
        ],
      ),
    );
  }
}

class PulseHearts extends StatefulWidget {
  PulseHearts({super.key});

  @override
  State<PulseHearts> createState() => _PulseHeartsState();
}

class _PulseHeartsState extends State<PulseHearts>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 900),
    );
    _scale = Tween<double>(
      begin: 0.9,
      end: 1.1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ScaleTransition(
        scale: _scale,
        child: Icon(Icons.favorite, color: Color(0xFFFFC1D9), size: 28),
      ),
    );
  }
}
