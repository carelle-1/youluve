import 'dart:async';
import 'dart:io' show WebSocket, File, SocketException;
import 'dart:math' as math;
import 'dart:convert' show json;
import 'package:http/http.dart' as http;
import '../theme/app_colors.dart';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/screens/chat_screen.dart';
import '../utils/encoding_helper.dart';

import 'profile_screen.dart';
import 'binance_verification_screen.dart';
import 'invitations_screen.dart';
import 'ma_personnalite_screen.dart';
import 'user_personnalite_screen.dart';

import 'profile_posts_screen.dart';

import 'match_guess_screen.dart';

import 'user_questions_form_screen.dart';

import '../services/user_service.dart';

import '../services/auth_service.dart';

import '../config/endpoints.dart';

import '../models/social.dart';
import '../models/questionnaire.dart';

import 'package:video_player/video_player.dart';
import 'package:image_picker/image_picker.dart';

import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/io.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/local_notification_service.dart';
import '../services/firestore_social_service.dart';
import '../services/gemini_service.dart';

class HomeScreen extends StatefulWidget {
  HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _selectedIndex = 0;

  int _pendingInvitations = 0;

  late AnimationController _fadeController;

  late Animation<double> _fadeAnimation;

  late AnimationController _scaleController;

  late Animation<double> _scaleAnimation;

  bool _loadingNotifications = false;

  List<AppNotification> _notifications = [];

  int _unreadNotifications = 0;
  int _unreadChatCount = 0;
  int _unreadChatCountLive = 0;
  int _unreadChatCountApi = 0;
  StreamSubscription<Map<int, int>>? _unreadChatSub;
  StreamSubscription<Map<int, int>>? _unreadChatApiSub;
  StreamSubscription<List<Map<String, dynamic>>>? _newMessagesSub;
  StreamSubscription<User?>? _authStateSub;
  Timer? _unreadChatRetry;
  String? _activeUid;

  // Variables pour la recherche et le profil utilisateur
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<UserSummary> _searchResults = [];
  bool _isSearching = false;
  String? _currentUserName;
  String? _currentUserProfileImageUrl;

  // Pour éviter les doubles notifications
  final Set<String> _notifiedConversations = {};
  Timer? _notificationCleanupTimer;

  final GlobalKey<_HomeContentState> _homeKey = GlobalKey<_HomeContentState>();

  // Liste des écrans disponibles

  late List<Widget> _screens;

  // Titres pour l'AppBar

  final List<String> _screenTitles = ['Accueil', 'Discussions', 'Profil'];

  @override
  void initState() {
    super.initState();

    _screens = [
      HomeContent(key: _homeKey),
      ChatScreen(onAddFriendRequested: () => _onTabTapped(0)),
      ProfileScreen(),
    ];

    // Initialiser les animations

    _fadeController = AnimationController(
      vsync: this,

      duration: Duration(milliseconds: 800),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _fadeController, curve: Curves.easeInOut),
    );

    _scaleController = AnimationController(
      vsync: this,

      duration: Duration(milliseconds: 500),
    );

    _scaleAnimation = Tween<double>(begin: 0.95, end: 1.0).animate(
      CurvedAnimation(parent: _scaleController, curve: Curves.elasticOut),
    );

    // Démarrer les animations

    _fadeController.forward();

    _scaleController.forward();

    _loadNotifications();

    // Charger immédiatement les messages non lus au démarrage
    _loadUnreadMessagesOnStartup();

    _bindUnreadChats();
    _refreshUnreadChatsNow();
    _activeUid = FirebaseAuth.instance.currentUser?.uid;
    _authStateSub = FirebaseAuth.instance.authStateChanges().listen(
      _handleAuthStateChanged,
    );

    // Ajouter un observateur pour le cycle de vie de l'app
    WidgetsBinding.instance.addObserver(this);

    // Charger les informations de l'utilisateur
    _loadCurrentUserProfile();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Recharger les messages non lus quand l'app revient au premier plan
      _refreshUnreadChatsNow();
      _checkNewMessagesOnResume();
    }
  }

  // Charger les messages non lus au démarrage de l'application
  Future<void> _loadUnreadMessagesOnStartup() async {
    try {
      // Charger depuis Firestore
      final firestoreData =
          await FirestoreSocialService.getUnreadMessagesByPartnerFromApi();
      if (!mounted) return;

      // Charger depuis l'API
      final apiData = await UserService.getUnreadMessagesByPartnerFromApi();
      if (!mounted) return;

      // Fusionner les données
      final mergedData = <int, int>{};
      for (final entry in firestoreData.entries) {
        mergedData[entry.key] = entry.value;
      }
      for (final entry in apiData.entries) {
        final existing = mergedData[entry.key] ?? 0;
        mergedData[entry.key] = existing > entry.value ? existing : entry.value;
      }

      final total = mergedData.values.fold<int>(0, (a, b) => a + b);

      if (total > 0 && mounted) {
        // Afficher les notifications pour les messages non lus
        await _showNotificationsForUnreadMessages(mergedData);
      }

      setState(() {
        _unreadChatCountApi = total;
        _unreadChatCount = total;
      });
    } catch (e) {
      // Ignorer les erreurs
    }
  }

  // Vérifier les nouveaux messages quand l'app reprend
  Future<void> _checkNewMessagesOnResume() async {
    try {
      final data = await UserService.getUnreadMessagesByPartnerFromApi();
      if (!mounted) return;

      final total = data.values.fold<int>(0, (a, b) => a + b);

      if (total > 0) {
        // Afficher les notifications
        await _showNotificationsForUnreadMessages(data);
      }

      setState(() {
        _unreadChatCountApi = total;
        _unreadChatCount = _unreadChatCountLive > total
            ? _unreadChatCountLive
            : total;
      });
    } catch (e) {
      // Ignorer les erreurs
    }
  }

  // Afficher les notifications pour les messages non lus
  Future<void> _showNotificationsForUnreadMessages(
    Map<int, int> unreadData,
  ) async {
    if (unreadData.isEmpty) return;

    try {
      // Obtenir les détails des conversations
      final conversations =
          await FirestoreSocialService.getChatConversationsWithUnread();

      for (final convo in conversations) {
        final partnerId = convo['partner_id'] as int?;
        final partnerName = convo['partner_name'] as String? ?? 'Quelqu\'un';
        final lastMessage = convo['last_message'] as String? ?? '';
        final unreadCount = convo['unread_count'] as int? ?? 0;

        if (unreadCount > 0 &&
            partnerName.isNotEmpty &&
            partnerName != 'Quelqu\'un') {
          // Vérifier si cette conversation n'a pas déjà été notifiée
          final convoKey = '${partnerId}_$unreadCount';
          if (!_notifiedConversations.contains(convoKey)) {
            _notifiedConversations.add(convoKey);

            await LocalNotificationService.showNewMessageNotification(
              senderName: partnerName,
              messagePreview: lastMessage.length > 50
                  ? '${lastMessage.substring(0, 50)}...'
                  : lastMessage,
              payload: '{"conversation_id": $partnerId}',
            );
          }
        }
      }
    } catch (e) {
      // Fallback: afficher une notification simple
      final total = unreadData.values.fold<int>(0, (a, b) => a + b);
      if (total > 0) {
        await LocalNotificationService.showNewMessageNotification(
          senderName: 'Nouveaux messages',
          messagePreview: '$total message(s) non lu(s)',
          payload: '{"type": "chat"}',
        );
      }
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();

    _scaleController.dispose();
    _unreadChatSub?.cancel();
    _unreadChatApiSub?.cancel();
    _newMessagesSub?.cancel();
    _authStateSub?.cancel();
    _unreadChatRetry?.cancel();

    // Retirer l'observateur du cycle de vie
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  void _onTabTapped(int index) {
    if (index == 1) {
      final canChat = _homeKey.currentState?.canAccessChat() ?? true;

      if (!canChat) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Vous devez tous les deux répondre au questionnaire avant de discuter.',
            ),

            backgroundColor: Colors.orange,

            behavior: SnackBarBehavior.floating,

            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );

        return;
      }
    }

    setState(() {
      _selectedIndex = index;
      if (_selectedIndex == 2) {
        // Refresh profile screen when going to onglet Profil
        _screens[2] = ProfileScreen();
      }
      _scaleController.reset();
      _scaleController.forward();
    });

    if (index == 0) {
      // Refresh home data when returning to home tab
      _homeKey.currentState?.refreshUsers();
      _homeKey.currentState?.refreshMatches();
      _homeKey.currentState?.refreshCustomInterests();
    }

    if (index == 1) {
      _refreshUnreadChatsNow();
      // Réinitialiser le compteur de notifications locales quand l'utilisateur consulte les messages
      LocalNotificationService.resetMessageCount();
      _notifiedConversations.clear();
    }
  }

  Future<void> _loadNotifications() async {
    if (_loadingNotifications) return;

    setState(() => _loadingNotifications = true);

    try {
      final data = await UserService.getNotifications();
      final unread = data.where((n) => !n.isRead).toList();

      if (!mounted) return;

      setState(() {
        _notifications = unread;

        _unreadNotifications = unread.length;

        _loadingNotifications = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() => _loadingNotifications = false);
    }
  }

  void _bindUnreadChats() {
    debugPrint('[HOME] _bindUnreadChats() appelé');
    if (FirebaseAuth.instance.currentUser == null) {
      debugPrint(
        '[HOME] Pas d\'utilisateur connecté, annulation des abonnements',
      );
      _unreadChatSub?.cancel();
      _unreadChatApiSub?.cancel();
      _unreadChatRetry?.cancel();
      _newMessagesSub?.cancel();
      if (!mounted) return;
      setState(() {
        _unreadChatCount = 0;
        _unreadChatCountLive = 0;
        _unreadChatCountApi = 0;
      });
      return;
    }

    debugPrint('[HOME] Utilisateur connecté, configuration des abonnements');

    _unreadChatSub?.cancel();
    _unreadChatApiSub?.cancel();
    _unreadChatRetry?.cancel();
    _newMessagesSub?.cancel();

    // Écouter les messages non lus depuis Firestore (temps réel)
    debugPrint('[HOME] Abonnement à watchUnreadMessagesByPartner');
    _unreadChatSub = FirestoreSocialService.watchUnreadMessagesByPartner()
        .listen(
          (data) {
            debugPrint('[HOME] Données Firestore reçues: $data');
            if (!mounted) return;
            final total = data.values.fold<int>(0, (a, b) => a + b);
            debugPrint('[HOME] Total messages non lus Firestore: $total');
            _unreadChatCountLive = total;
            _unreadChatCount = _unreadChatCountLive > _unreadChatCountApi
                ? _unreadChatCountLive
                : _unreadChatCountApi;
            if (mounted) {
              setState(() {});
            }
          },
          onError: (e) {
            debugPrint('[HOME] Erreur watchUnreadMessagesByPartner: $e');
          },
        );

    // Écouter les messages non lus depuis l'API Django
    debugPrint('[HOME] Abonnement à watchUnreadMessagesByPartnerFromApi');
    _unreadChatApiSub = UserService.watchUnreadMessagesByPartnerFromApi()
        .listen(
          (data) {
            debugPrint('[HOME] Données API reçues: $data');
            if (!mounted) return;
            final total = data.values.fold<int>(0, (a, b) => a + b);
            debugPrint('[HOME] Total messages non lus API: $total');
            _unreadChatCountApi = total;
            _unreadChatCount = _unreadChatCountLive > _unreadChatCountApi
                ? _unreadChatCountLive
                : _unreadChatCountApi;
            if (mounted) {
              setState(() {});
            }
          },
          onError: (e) {
            debugPrint('[HOME] Erreur watchUnreadMessagesByPartnerFromApi: $e');
            if (!mounted) return;
            _unreadChatRetry = Timer(Duration(seconds: 3), _bindUnreadChats);
          },
        );

    // Écouter les nouveaux messages pour afficher les notifications locales
    debugPrint('[HOME] Abonnement à watchNewMessages');
    _newMessagesSub = FirestoreSocialService.watchNewMessages().listen(
      (messages) async {
        debugPrint('[HOME] ===== NOUVEAUX MESSAGES REÇUS =====');
        debugPrint('[HOME] Nombre de conversations: ${messages.length}');
        debugPrint('[HOME] Messages: $messages');

        if (!mounted) return;

        if (messages.isEmpty) {
          debugPrint('[HOME] Aucun message à notifier (liste vide)');
          return;
        }

        // Afficher une notification pour chaque conversation avec des messages non lus
        for (final msg in messages) {
          final convoId = msg['conversation_id']?.toString() ?? '';
          final partnerName =
              msg['partner_name']?.toString() ?? 'Nouveau message';
          final lastMessage = msg['last_message']?.toString() ?? '';
          final unreadCount = msg['unread_count'] as int? ?? 0;

          debugPrint(
            '[HOME] Conversation: $convoId, Partenaire: $partnerName, Non lus: $unreadCount',
          );
          debugPrint('[HOME] Message complet: $msg');

          if (unreadCount > 0 &&
              partnerName.isNotEmpty &&
              partnerName != 'Quelqu\'un') {
            debugPrint(
              '[HOME] Condition REMPLIE pour notification - unreadCount=$unreadCount, partnerName=$partnerName',
            );

            // Utiliser un timestamp pour éviter les doubles notifications
            final convoKey = '${convoId}_$unreadCount';

            debugPrint('[HOME] Clé de conversation: $convoKey');
            debugPrint(
              '[HOME] _notifiedConversations contains: ${_notifiedConversations.contains(convoKey)}',
            );

            // Stocker le timestamp avec la clé pour pouvoir nettoyer les anciennes entrées
            if (_notifiedConversations.contains(convoKey)) {
              debugPrint('[HOME] Conversation déjà notifiée, ignorée');
              continue;
            }

            _notifiedConversations.add(convoKey);
            debugPrint('[HOME] Ajout de $convoKey à _notifiedConversations');

            // Afficher la notification locale
            await LocalNotificationService.showNewMessageNotification(
              senderName: partnerName,
              messagePreview: lastMessage.length > 50
                  ? '${lastMessage.substring(0, 50)}...'
                  : lastMessage,
              payload: '{"conversation_id": $convoId}',
            );

            // Journaliser pour le débogage
            debugPrint(
              'Notification affichée pour: $partnerName, conversation: $convoId',
            );
          } else {
            debugPrint(
              '[HOME] Condition NON remplie - unreadCount: $unreadCount, partnerName: $partnerName',
            );
          }
        }
      },
      onError: (e) {
        // Journaliser l'erreur pour le débogage
        debugPrint('[HOME] Erreur watchNewMessages: $e');
      },
    );
  }

  void _handleAuthStateChanged(User? user) {
    final nextUid = user?.uid;
    if (nextUid == _activeUid) return;
    _activeUid = nextUid;
    if (!mounted) return;
    if (nextUid == null) {
      _unreadChatSub?.cancel();
      _unreadChatApiSub?.cancel();
      _unreadChatRetry?.cancel();
      setState(() {
        _unreadChatCount = 0;
        _unreadChatCountLive = 0;
        _unreadChatCountApi = 0;
      });
      return;
    }
    setState(() {
      _unreadChatCount = 0;
      _unreadChatCountLive = 0;
      _unreadChatCountApi = 0;
    });
    _bindUnreadChats();
    _refreshUnreadChatsNow();
  }

  Future<void> _refreshUnreadChatsNow() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final data = await UserService.getUnreadMessagesByPartnerFromApi();
      if (!mounted) return;
      _unreadChatCountApi = data.values.fold<int>(0, (a, b) => a + b);
      setState(() {
        _unreadChatCount = _unreadChatCountLive > _unreadChatCountApi
            ? _unreadChatCountLive
            : _unreadChatCountApi;
      });
    } catch (_) {}
  }

  // Charger les informations du profil utilisateur actuel
  Future<void> _loadCurrentUserProfile() async {
    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        final firstName = (data['first_name'] ?? '').toString();
        final lastName = (data['last_name'] ?? '').toString();
        setState(() {
          _currentUserName = '$firstName $lastName'.trim();
          _currentUserProfileImageUrl =
              (data['profile_image_url'] ?? data['profile_image'])?.toString();
        });
      }
    } catch (e) {
      debugPrint('Erreur chargement profil: $e');
    }
  }

  // Rechercher des utilisateurs - utilise la recherche existante dans HomeContent
  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      // Effacer la recherche dans HomeContent
      _homeKey.currentState?.clearSearch();
      return;
    }

    setState(() => _isSearching = true);

    try {
      // Obtenir tous les utilisateurs et filtrer localement
      final allUsers = await UserService.getUsers();
      final queryLower = query.toLowerCase().trim();

      // Filtrer les utilisateurs par nom ou email
      final filteredUsers = allUsers.where((user) {
        final fullName = '${user.firstName} ${user.lastName}'.toLowerCase();
        final email = user.email.toLowerCase();
        return fullName.contains(queryLower) || email.contains(queryLower);
      }).toList();

      if (mounted) {
        setState(() {
          _searchResults = filteredUsers;
          _isSearching = false;
        });

        // Mettre à jour la recherche dans HomeContent pour afficher les résultats
        _homeKey.currentState?.setSearchQuery(query);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchResults = [];
          _isSearching = false;
        });
      }
    }
  }

  // Naviguer vers le profil public d'un utilisateur (non utilisé maintenant)
  void _navigateToUserProfile(UserSummary user) {
    // Cette méthode n'est plus utilisée car la recherche se fait dans le card
  }

  UserSummary _stubPartner(int id) {
    return UserSummary(
      id: id,

      email: '',

      firstName: '',

      lastName: '',

      gender: null,

      profileImageUrl: null,

      coverImageUrl: null,
    );
  }

  String _formatTimeAgo(String value) {
    DateTime? date;

    try {
      date = DateTime.parse(value);
    } catch (_) {
      date = null;
    }

    if (date == null) return '';

    final now = DateTime.now();

    final difference = now.difference(date);

    if (difference.inSeconds < 60) return 'À l\'instant';

    if (difference.inMinutes < 60) return 'Il y a ${difference.inMinutes}min';

    if (difference.inHours < 24) return 'Il y a ${difference.inHours}h';

    return '${date.day}/${date.month}/${date.year}';
  }

  Future<void> _shareAppOnWhatsApp() async {
    final appLink = Endpoints.appDownloadUrl.trim().isNotEmpty
        ? Endpoints.appDownloadUrl
        : Endpoints.playStoreUrl;
    final message =
        'âœ¨ðŸ’• Hey !\n'
        'ðŸ“² Telecharge YouLuve pour matcher avec moi ðŸ’‘\n'
        'ðŸ”¥ Testons notre compatibilite, comparons notre reponses et vivons une experience fun ensemble.\n'
        // 'ðŸš€ Rejoignez-moi ici : $appLink\n'
        'ðŸ’– YouLuve';
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(message)}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible d ouvrir WhatsApp pour le partage.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        final shouldClose = await _showFestiveExitDialog();
        if (shouldClose) {
          await SystemNavigator.pop();
        }
        return false;
      },
      child: Scaffold(
        extendBody: true,

        appBar: PreferredSize(
          preferredSize: Size.fromHeight(80),

          child: AnimatedContainer(
            duration: Duration(milliseconds: 300),

            height: 80,

            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,

                end: Alignment.bottomRight,

                colors: [
                  Color(0xFFFF5C9E),
                  Color(0xFFFF5C9E),
                  Color(0xFFFF8A55),

                  // Color(0xFFFF5C9E),
                  // Color(0xFFFF8A55),
                  // Color(0xFFFFB866),   1  *
                ],
                stops: [0.0, 0.5, 1.0],
              ),

              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.3),

                  blurRadius: 20,

                  spreadRadius: 5,
                ),
              ],

              borderRadius: _selectedIndex == 2
                  ? BorderRadius.zero
                  : BorderRadius.vertical(bottom: Radius.circular(20)),
            ),

            child: AppBar(
              backgroundColor: Colors.transparent,

              elevation: 0,
              automaticallyImplyLeading: false,

              centerTitle: true,

              title: _selectedIndex == 0
                  ? Row(
                      children: [
                        // Image "Youluve" à gauche
                        Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              Colors.white,
                              BlendMode.srcIn,
                            ),
                            child: Image.asset(
                              'assets/icon/youluve.png',
                              width: 68,
                              height: 26,
                            ),
                          ),
                        ),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: 220),
                            child: _buildSearchBarInAppBar(),
                          ),
                        ),
                      ],
                    )
                  : AnimatedSwitcher(
                      duration: Duration(milliseconds: 300),

                      transitionBuilder: (child, animation) {
                        return SlideTransition(
                          position: Tween<Offset>(
                            begin: Offset(0.0, -0.5),

                            end: Offset.zero,
                          ).animate(animation),

                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        );
                      },

                      child: Text(
                        _screenTitles[_selectedIndex],

                        key: ValueKey(_screenTitles[_selectedIndex]),

                        style: TextStyle(
                          fontSize: 22,

                          fontWeight: FontWeight.w700,

                          color: Colors.white,

                          shadows: [
                            Shadow(
                              color: Colors.black26,

                              blurRadius: 4,

                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),

              leading: _selectedIndex == 0 ? null : null,

              actions: _selectedIndex == 0
                  ? [
                      // Photo de profil à droite
                      _buildProfileAvatarButton(),
                      SizedBox(width: 8),
                      // Icône de notification
                      ScaleTransition(
                        scale: _scaleAnimation,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            IconButton(
                              icon: Image.asset(
                                'assets/icon/notification.png',
                                width: 24,
                                height: 24,
                                color: Colors.white,
                              ),
                              onPressed: _showNotifications,
                            ),
                            if (_unreadNotifications > 0)
                              Positioned(
                                right: 4,
                                top: 4,
                                child: Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Badge(
                                    backgroundColor: Colors.orange,
                                    label: Text(
                                      _unreadNotifications.toString(),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.more_vert, color: Colors.white),
                        tooltip: 'Filtrer par centre d\'intérêt',
                        onPressed: () {
                          _homeKey.currentState?.showInterestFilterMenu(
                            context,
                          );
                        },
                      ),
                    ]
                  : _selectedIndex == 2
                  ? [
                      IconButton(
                        icon: Icon(Icons.menu_rounded, color: Colors.white),
                        onPressed: _showProfileMenu,
                      ),
                    ]
                  : null,
            ),
          ),
        ),

        body: FadeTransition(
          opacity: _fadeAnimation,

          child: ScaleTransition(
            scale: _scaleAnimation,

            child: _screens[_selectedIndex],
          ),
        ),

        bottomNavigationBar: _buildCustomBottomNavBar(),
      ),
    );
  }

  Future<bool> _showFestiveExitDialog() async {
    final shouldClose = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFF6FB), Colors.white, Color(0xFFFFEDF8)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.primary.withOpacity(0.25)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.2),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  duration: Duration(milliseconds: 650),
                  tween: Tween(begin: 0.9, end: 1.08),
                  curve: Curves.easeOutBack,
                  builder: (context, scale, child) {
                    return Transform.scale(scale: scale, child: child);
                  },
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [Color(0xFFFFD9ED), Color(0xFFFFBFE0)],
                          ),
                        ),
                      ),
                      Icon(
                        Icons.celebration_rounded,
                        color: AppColors.primaryDark,
                        size: 42,
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Voulez-vous vraiment fermer l\'application ?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDarker,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Votre session restera connectee.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                ),
                SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text('Non'),
                      ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text('Oui'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return shouldClose == true;
  }

  // Méthode pour construire la barre de recherche dans l'AppBar
  // Widget _buildSearchBarInAppBar() {
  //   return Container(
  //     height: 34,
  //     decoration: BoxDecoration(
  //       color: Colors.white.withOpacity(0.95),
  //       borderRadius: BorderRadius.circular(17),
  //       boxShadow: [
  //         BoxShadow(
  //           color: Colors.black.withOpacity(0.1),
  //           blurRadius: 8,
  //           offset: Offset(0, 2),
  //         ),
  //       ],
  //     ),
  //     child: TextField(
  //       controller: _searchController,
  //       onChanged: (value) {
  //         setState(() {
  //           _searchQuery = value;
  //         });
  //         // Rechercher en temps réel
  //         if (value.trim().isNotEmpty) {
  //           _searchUsers(value);
  //         } else {
  //           setState(() {
  //             _searchResults = [];
  //           });
  //         }
  //       },
  //       onSubmitted: (value) {
  //         if (value.trim().isNotEmpty) {
  //           _searchUsers(value);
  //         }
  //       },
  //       decoration: InputDecoration(
  //         hintText: 'Rechercher...',
  //         hintStyle: TextStyle(
  //           color: Colors.grey[500],
  //           fontSize: 12,
  //         ),
  //         prefixIcon: Icon(
  //           Icons.search,
  //           color: AppColors.primary,
  //           size: 16,
  //         ),
  //         suffixIcon: _searchQuery.isNotEmpty
  //             ? IconButton(
  //                 icon: Icon(
  //                   Icons.clear,
  //                   color: Colors.grey[400],
  //                   size: 14,
  //                 ),
  //                 onPressed: () {
  //                   _searchController.clear();
  //                   setState(() {
  //                     _searchQuery = '';
  //                     _searchResults = [];
  //                   });
  //                 },
  //               )
  //             : null,
  //         border: InputBorder.none,
  //         contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  //       ),
  //       style: TextStyle(
  //         fontSize: 12,
  //         color: Colors.black87,
  //       ),
  //     ),
  //   );
  // }

  Widget _buildSearchBarInAppBar() {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (value) {
          setState(() {
            _searchQuery = value;
          });

          if (value.trim().isNotEmpty) {
            _searchUsers(value);
          } else {
            setState(() {
              _searchResults = [];
            });
            _homeKey.currentState?.clearSearch();
          }
        },
        onSubmitted: (value) {
          if (value.trim().isNotEmpty) {
            _searchUsers(value);
          }
        },
        decoration: InputDecoration(
          hintText: "Rechercher...",
          hintStyle: TextStyle(color: Colors.grey, fontSize: 11),
          prefixIcon: Icon(Icons.search, color: AppColors.primary, size: 18),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(Icons.clear, size: 16, color: Colors.grey),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _searchResults = [];
                    });
                    _homeKey.currentState?.clearSearch();
                  },
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          contentPadding: EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          filled: true,
          fillColor: Colors.transparent,
        ),
        style: TextStyle(fontSize: 12, color: Colors.black87),
      ),
    );
  }

  // Méthode pour construire le bouton de photo de profil
  Widget _buildProfileAvatarButton() {
    // Déterminer l'URL de la photo de profil et l'initiale
    String? profileUrl = _currentUserProfileImageUrl;
    String name = _currentUserName ?? '';
    String initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    return GestureDetector(
      onTap: () {
        // Naviguer vers le profil ou ouvrir un menu
        _onTabTapped(2); // Aller à l'onglet profil
      },
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 4,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: ClipOval(
          child: profileUrl != null && profileUrl.isNotEmpty
              ? Image.network(
                  profileUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      _buildDefaultAvatar(initial),
                )
              : _buildDefaultAvatar(initial),
        ),
      ),
    );
  }

  // Avatar par défaut si pas d'image - affiche la première lettre du nom
  Widget _buildDefaultAvatar(String initial) {
    return Container(
      color: AppColors.primary,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildCustomBottomNavBar() {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 300),
          height: 80,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.78),
            borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
            border: Border.all(color: Colors.white.withOpacity(0.9), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18),
                blurRadius: 18,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, 'assets/icon/home.png', 'Accueil'),
              _buildNavItem(
                1,
                'assets/icon/discussion.png',
                'Discussions',
                badgeCount: _unreadChatCount,
              ),
              _buildNavItem(2, 'assets/icon/profil.png', 'Profil'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    String iconAsset,
    String label, {
    int badgeCount = 0,
  }) {
    final isSelected = _selectedIndex == index;

    return GestureDetector(
      onTap: () => _onTabTapped(index),

      child: AnimatedContainer(
        duration: Duration(milliseconds: 300),

        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),

        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withOpacity(0.1)
              : Colors.transparent,

          borderRadius: BorderRadius.circular(20),
        ),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: Duration(milliseconds: 300),

                  padding: EdgeInsets.all(8),

                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primary
                        : Colors.white.withOpacity(0.7),

                    shape: BoxShape.circle,

                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withOpacity(0.4),

                              blurRadius: 10,

                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),

                  child: Image.asset(
                    iconAsset,
                    width: 20,
                    height: 20,
                    color: isSelected ? Colors.white : AppColors.primaryDark,
                  ),
                ),
                if (badgeCount > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      constraints: BoxConstraints(minWidth: 18, maxWidth: 28),
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.2),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        badgeCount > 99 ? '99+' : badgeCount.toString(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),

            SizedBox(height: 4),

            Text(
              label,

              style: TextStyle(
                fontSize: 11,

                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,

                color: isSelected ? AppColors.primary : AppColors.primaryDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showNotifications() {
    showModalBottomSheet(
      context: context,

      backgroundColor: Colors.transparent,

      isScrollControlled: true,

      builder: (context) {
        bool requested = false;

        bool modalLoading = true;

        List<AppNotification> modalNotifications = List<AppNotification>.from(
          _notifications,
        );

        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> fetch() async {
              try {
                final data = await UserService.getNotifications();
                final unreadData = data.where((n) => !n.isRead).toList();

                if (!context.mounted) return;

                modalNotifications = unreadData;

                final unread = unreadData.length;

                if (mounted) {
                  setState(() {
                    _notifications = unreadData;

                    _unreadNotifications = unread;
                  });
                }
              } catch (_) {
                if (!context.mounted) return;
              } finally {
                if (context.mounted) {
                  setModalState(() {
                    modalLoading = false;
                  });
                }
              }
            }

            if (!requested) {
              requested = true;

              modalLoading = true;

              fetch();
            }

            final sentInvitations =
                _homeKey.currentState?.sentInvitations ?? <Invitation>[];
            final pendingSentInvitations = sentInvitations
                .where((i) => i.status.toLowerCase().trim() == 'pending')
                .toList();

            final items = <_NotificationView>[
              ...modalNotifications.map((n) => _NotificationView.fromApp(n)),

              ...pendingSentInvitations.map(
                (i) => _NotificationView.fromSentInvitation(i),
              ),
            ];

            return DraggableScrollableSheet(
              initialChildSize: 0.5,

              minChildSize: 0.32,

              maxChildSize: 0.8,

              builder: (context, scrollController) {
                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,

                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(25),
                    ),

                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withOpacity(0.2),

                        blurRadius: 30,

                        spreadRadius: 5,
                      ),
                    ],
                  ),

                  child: Column(
                    children: [
                      Container(
                        width: 60,

                        height: 5,

                        margin: EdgeInsets.symmetric(vertical: 12),

                        decoration: BoxDecoration(
                          color: Colors.grey[300],

                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),

                      Padding(
                        padding: EdgeInsets.all(20),

                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [
                            Text(
                              'Notifications',

                              style: TextStyle(
                                fontSize: 20,

                                fontWeight: FontWeight.bold,

                                color: AppColors.primaryDark,
                              ),
                            ),

                            Badge(
                              backgroundColor: AppColors.primary,

                              label: Text(
                                items.length.toString(),

                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),

                      Expanded(
                        child: modalLoading
                            ? Center(
                                child: CircularProgressIndicator(
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppColors.primary,
                                  ),
                                ),
                              )
                            : items.isEmpty
                            ? LayoutBuilder(
                                builder: (context, constraints) {
                                  return SingleChildScrollView(
                                    controller: scrollController,
                                    padding: EdgeInsets.all(24),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: constraints.maxHeight - 8,
                                      ),
                                      child: Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.notifications_none,
                                              size: 64,
                                              color: Colors.grey[300],
                                            ),
                                            SizedBox(height: 24),
                                            Text(
                                              'Aucune notification',
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.primaryDark,
                                              ),
                                            ),
                                            SizedBox(height: 6),
                                            Text(
                                              'Revenez plus tard pour voir les mises a jour.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: Colors.grey[600],
                                              ),
                                            ),
                                            SizedBox(height: 12),
                                            OutlinedButton.icon(
                                              onPressed: () {
                                                setModalState(() {
                                                  modalLoading = true;
                                                });
                                                fetch();
                                              },
                                              icon: Icon(Icons.refresh),
                                              label: Text('Actualiser'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              )
                            : ListView.builder(
                                controller: scrollController,

                                padding: EdgeInsets.symmetric(horizontal: 20),

                                itemCount: items.length,

                                itemBuilder: (context, index) {
                                  final n = items[index];

                                  return GestureDetector(
                                    onTap: () async {
                                      final matchId = int.tryParse(
                                        n.data?['match_id']?.toString() ?? '',
                                      );
                                      final partnerId = int.tryParse(
                                        n.data?['partner_id']?.toString() ?? '',
                                      );

                                      if (!n.isLocal &&
                                          n.id != 0 &&
                                          !n.isRead) {
                                        try {
                                          await UserService.notificationRead(
                                            n.id,
                                          );
                                          await fetch();
                                        } catch (_) {}
                                      }

                                      if (!n.isLocal &&
                                          matchId != null &&
                                          partnerId != null) {
                                        final partner = _stubPartner(partnerId);
                                        Navigator.pop(context);
                                        final completed =
                                            await Navigator.push<bool>(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    MatchGuessScreen(
                                                      matchId: matchId,
                                                      partner: partner,
                                                    ),
                                              ),
                                            );
                                        if (completed == true) {
                                          _homeKey.currentState
                                              ?.refreshMatches();
                                        }
                                        return;
                                      }

                                      await _showNotificationDetails(n);
                                    },

                                    child: _buildNotificationItem(
                                      icon: n.type == 'sent_invitation'
                                          ? Icons.send_rounded
                                          : n.type == 'invitation'
                                          ? Icons.mail_rounded
                                          : Icons.notifications_active_rounded,

                                      title: n.title,

                                      subtitle: n.message,

                                      time: _formatTimeAgo(n.createdAt),

                                      color: AppColors.primary,
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showProfileMenu() {
    showModalBottomSheet(
      context: context,

      isScrollControlled: true,
      backgroundColor: Colors.white,
      barrierColor: Colors.black.withOpacity(0.35),

      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),

      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: [
              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/3916651.png'),

                title: Text('Invitations'),

                onTap: () {
                  Navigator.pop(sheetContext);

                  _showInvitationsSheet();
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/profil.png'),

                title: Text('Profil'),

                onTap: () {
                  Navigator.pop(sheetContext);
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon(
                  'assets/icon/discussion.png',
                ),

                title: Text('Ma personnalite'),

                onTap: () {
                  Navigator.pop(sheetContext);

                  Navigator.push(
                    this.context,
                    MaterialPageRoute(builder: (_) => MaPersonnaliteScreen()),
                  );
                },
              ),

              ListTile(
                leading: _buildPinkCircleIcon(Icons.verified_rounded),
                title: Text('certifier mon compte'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    this.context,
                    MaterialPageRoute(
                      builder: (_) => BinanceVerificationScreen(),
                    ),
                  );
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/3917317.png'),

                title: Text('Mes photos'),

                onTap: () {
                  Navigator.pop(sheetContext);

                  Navigator.push(
                    this.context,

                    MaterialPageRoute(builder: (_) => ProfilePostsScreen()),
                  );
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/photo.png'),

                title: Text('Ajouter une photo'),

                onTap: () {
                  Navigator.pop(sheetContext);

                  Navigator.push(
                    this.context,

                    MaterialPageRoute(
                      builder: (_) => ProfilePostsScreen(openCreate: true),
                    ),
                  );
                },
              ),

              ListTile(
                leading: _buildPinkCircleIcon(Icons.star_border),
                title: Text('Centre d\'intérêt'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showCentreInteretForm();
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/whatsapp.png'),
                title: Text('Partager'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _shareAppOnWhatsApp();
                },
              ),

              ListTile(
                leading: _buildPinkCircleIcon(Icons.help_outline_rounded),
                title: Text('Aide'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    this.context,
                    MaterialPageRoute(
                      builder: (_) => const WelcomeHelpScreen(),
                    ),
                  );
                },
              ),

              ListTile(
                leading: _buildPinkCircleAssetIcon('assets/icon/connexion.png'),

                title: Text('Deconnexion'),

                onTap: () async {
                  Navigator.pop(sheetContext);

                  try {
                    await AuthService.logout().timeout(Duration(seconds: 5));
                  } catch (_) {}

                  if (!mounted) return;

                  Navigator.pushNamedAndRemoveUntil(
                    this.context,
                    '/',
                    (route) => false,
                  );
                },
              ),

              ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.delete_forever, color: Colors.red),
                ),
                title: Text(
                  'Supprimer mon compte',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showDeleteAccountConfirmation();
                },
              ),

              SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveInterestToCustomList(String value) async {
    if (value.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getStringList('custom_interests') ?? [];
      if (!existing.contains(value)) {
        existing.add(value);
        await prefs.setStringList('custom_interests', existing);
      }
    } catch (_) {}
  }

  void _showDeleteAccountConfirmation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red, size: 24),
              SizedBox(width: 8),
              Text(
                'Supprimer mon compte',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
        content: Text(
          'Êtes-vous sûr de vouloir supprimer définitivement votre compte ? Cette action est irréversible et toutes vos données seront perdues.',
          style: TextStyle(fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Annuler', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await _deleteAccount();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text('Supprimer', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccount() async {
    try {
      final firebaseUser = FirebaseAuth.instance.currentUser;
      debugPrint('[DELETE] Firebase user: ${firebaseUser?.uid}');

      if (firebaseUser == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Aucun utilisateur connecté'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      final uid = firebaseUser.uid;

      try {
        debugPrint('[DELETE] Suppression des données Firestore...');
        await FirestoreSocialService.deleteUserData(uid);
        debugPrint('[DELETE] Données Firestore supprimées');
      } catch (e) {
        debugPrint('[DELETE] Erreur suppression Firestore: $e');
      }

      try {
        debugPrint('[DELETE] Marquage du compte comme supprimé...');
        await FirestoreSocialService.updateProfileFields({
          'is_deleted': true,
          'deleted_at': DateTime.now().toIso8601String(),
          'is_active': false,
        });
        debugPrint('[DELETE] Compte marqué comme supprimé dans Firestore');
      } catch (e) {
        debugPrint('[DELETE] Erreur mise à jour Firestore: $e');
      }

      try {
        debugPrint('[DELETE] Suppression du compte via API...');
        await UserService.deleteUserAccount();
        debugPrint('[DELETE] Compte supprimé via API');
      } catch (e) {
        debugPrint('[DELETE] Erreur suppression API: $e');
      }

      await ApiService.clearTokens();
      debugPrint('[DELETE] Tokens effacés');

      debugPrint('[DELETE] Déconnexion Firebase...');
      await FirebaseAuth.instance.signOut();
      debugPrint('[DELETE] Déconnecté');

      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
      }
    } on FirebaseAuthException catch (e) {
      debugPrint('[DELETE] FirebaseAuthException: ${e.code} - ${e.message}');
      if (mounted) {
        String message = 'Erreur lors de la suppression du compte';
        if (e.code == 'requires-recent-login') {
          message =
              'Suppression impossible: Veuillez vous reconnecter puis réessayer.';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message), backgroundColor: Colors.orange),
          );
          await FirebaseAuth.instance.signOut();
          if (mounted) {
            Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
          }
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      debugPrint('[DELETE] Exception: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // =====================================================================
  // MÉTHODES DE SAUVEGARDE ET CHARGEMENT LOCAL AMÉLIORÉES
  // =====================================================================

  Future<void> _saveLastCareerReligion({
    required String career,
    required String religion,
    String? village,
    String? ethnie,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Sauvegarder chaque valeur individuellement
      await prefs.setString('last_career', career);
      await prefs.setString('last_religion', religion);

      if (village != null && village.isNotEmpty) {
        await prefs.setString('last_village', village);
        debugPrint('[CentreInteret] Village sauvegardé: $village');
      }

      if (ethnie != null && ethnie.isNotEmpty) {
        await prefs.setString('last_ethnie', ethnie);
        debugPrint('[CentreInteret] Ethnie sauvegardée: $ethnie');
      }

      // Also save interest in combined format
      final interestParts = <String>[];
      interestParts.add('Carrière: $career');
      interestParts.add('Religion: $religion');
      if (village != null && village.isNotEmpty) {
        interestParts.add('Village: $village');
      }
      if (ethnie != null && ethnie.isNotEmpty) {
        interestParts.add('Ethnie: $ethnie');
      }
      final interestText = interestParts.join('; ');
      await prefs.setString('last_interest', interestText);

      // Vérifier que les données ont bien été sauvegardées
      final savedCareer = prefs.getString('last_career');
      final savedReligion = prefs.getString('last_religion');
      final savedVillage = prefs.getString('last_village');
      final savedEthnie = prefs.getString('last_ethnie');

      debugPrint(
        '[CentreInteret] Données sauvegardées localement: career=$savedCareer, religion=$savedReligion, village=$savedVillage, ethnie=$savedEthnie',
      );
      debugPrint('[CentreInteret] Interest text: $interestText');
    } catch (e) {
      debugPrint('[CentreInteret] Erreur sauvegarde locale: $e');
    }
  }

  Future<Map<String, String>> _loadLastCareerReligion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Appliquer la correction d'encodage sur toutes les valeurs chargees
      final career = EncodingHelper.fixEncoding(
        prefs.getString('last_career') ?? '',
      );
      final religion = EncodingHelper.fixEncoding(
        prefs.getString('last_religion') ?? '',
      );
      final village = EncodingHelper.fixEncoding(
        prefs.getString('last_village') ?? '',
      );
      final ethnie = EncodingHelper.fixEncoding(
        prefs.getString('last_ethnie') ?? '',
      );
      final interest = EncodingHelper.fixEncoding(
        prefs.getString('last_interest') ?? '',
      );

      debugPrint('[CentreInteret] === CHARGEMENT DEPUIS SHAREDPREFERENCES ===');
      debugPrint('[CentreInteret] career: "$career"');
      debugPrint('[CentreInteret] religion: "$religion"');
      debugPrint('[CentreInteret] village: "$village"');
      debugPrint('[CentreInteret] ethnie: "$ethnie"');
      debugPrint('[CentreInteret] interest: "$interest"');
      debugPrint('[CentreInteret] ===========================================');

      return {
        'career': career,
        'religion': religion,
        'village': village,
        'ethnie': ethnie,
        'interest': interest,
      };
    } catch (e) {
      debugPrint('[CentreInteret] Erreur chargement SharedPreferences: $e');
    }
    return {
      'career': '',
      'religion': '',
      'village': '',
      'ethnie': '',
      'interest': '',
    };
  }

  // =====================================================================
  // Liste des villages - vous pouvez ajouter ou modifier cette liste
  // =====================================================================
  static const List<String> villageOptions = [
    'Badjoun',
    'Bafang',
    'Bafoussam',
    'Bafang',
    'Banka',
    'Bana',
    'Bafou',
    'Bangou',
    'Foto',
    'Fossong-Wentcheng',
    'Foréké-Dschang',
    'Baloum',
    'Bamendjou',
    'Bamendjing',
    'Bameka',
    'Bangwa',
    'Bayangam',
    'Baham',
    'Bangou',
    'Dschang',
    'Fongo-Tongo',
    'Fokoué',
    'Penka-Michel',
    'Nkong-Zem',
    'Bassa',
    'Bulu',
    'Bouda',
    'Banekop',
    'Baganté',
    'Baham',
    'Peuls (Fulbé)',
    'Haoussa',
    'Kanuri',
    'Mandara',
    'Mafa',
    'Mousgoum',
    'Toupouri',
    'Massa',
    'Kotoko',
    'Arabes choa',
    'Bamoun',
    'Tikar',
    'Kom',
    'Nso (Banso)',
    'Bali',
    'Widikum',
    'Ewondo',
    'Bulu',
    'Eton',
    'Fang',
    'Manguissa',
    'Maka',
    'Njem',
    'Nzime',
    'Douala',
    'Bakoko',
    'Bassa',
    'Bakweri',
    'Oroko',
    'Isubu',
    'Limba',
    'Baka',
    'Bagyeli',
    'Bedzan',
    'Ngumba',
    'Kaka',
    'Bangando',
    'Gbaya',
    'Dii (Dourou)',
    'Mbum',
    'Tikar',
    'Bafoussam',
    'Baleng',
    'Bapi',
    'Bamougoum',
    'Bangangté',
    'Bazou',
    'Tonga',
    'Bassamba',
  ];

  Future<void> _showCentreInteretForm() async {
    final careerOptions = ['Étudiant', 'Salarié', 'Entrepreneur', 'Autre'];
    final religionOptions = ['Catholique', 'Protestant', 'Musulman', 'Autre'];

    String selectedCareer = careerOptions.first;
    String selectedReligion = religionOptions.first;
    String selectedVillage = villageOptions.isNotEmpty
        ? villageOptions.first
        : '';
    String otherCareer = '';
    String otherReligion = '';
    String otherVillage = '';
    bool isSaving = false;

    // Précharger depuis le profil (API), puis sauvegarde locale en fallback.
    // =====================================================================
    // ORDRE DE CHARGEMENT CORRIGÉ:
    // 1. D'abord essayer de lire directement depuis le cache ApiService (plus fiable)
    // 2. Ensuite utiliser AuthService.getProfile() comme source principale
    // 3. Enfinfallback sur _loadLastCareerReligion()
    // =====================================================================

    // =====================================================================
    // CORRECTION COMPLÈTE: Améliorer la logique de chargement avec fallback garanti
    // =====================================================================

    // Variables pour stocker les valeurs chargées
    String? loadedCareer;
    String? loadedReligion;
    String loadedVillage = '';

    // Étape 1: Essayer de charger depuis le cache SharedPreferences en premier (le plus fiable)
    debugPrint('[CentreInteret] ===========================================');
    debugPrint('[CentreInteret] CHARGEMENT DU FORMULAIRE - Étape 1');
    debugPrint('[CentreInteret] ===========================================');
    try {
      final cached = await _loadLastCareerReligion();
      if ((cached['career'] ?? '').isNotEmpty) {
        loadedCareer = cached['career'];
        debugPrint(
          '[CentreInteret] Career chargé depuis SharedPreferences: $loadedCareer',
        );
      }
      if ((cached['religion'] ?? '').isNotEmpty) {
        loadedReligion = cached['religion'];
        debugPrint(
          '[CentreInteret] Religion chargée depuis SharedPreferences: $loadedReligion',
        );
      }
      if ((cached['village'] ?? '').isNotEmpty) {
        loadedVillage = (cached['village'] ?? '').toString();
        debugPrint(
          '[CentreInteret] Village chargé depuis SharedPreferences: $loadedVillage',
        );
      }
    } catch (e) {
      debugPrint('[CentreInteret] Erreur chargement SharedPreferences: $e');
    }

    // Étape 2: Si pas de valeurs, charger aussi depuis SharedPreferences (village/ethnie)
    if (loadedVillage.isEmpty) {
      debugPrint(
        '[CentreInteret] Chargement village depuis SharedPreferences...',
      );
      try {
        final localData = await _loadLastCareerReligion();
        loadedVillage = (localData['village'] ?? '').toString().trim();
        debugPrint(
          '[CentreInteret] Village chargé depuis SharedPreferences: $loadedVillage',
        );
      } catch (e) {
        debugPrint(
          '[CentreInteret] Erreur chargement village SharedPreferences: $e',
        );
      }
    }

    // Étape 3: Si pas de valeurs, essayer le cache ApiService
    if ((loadedCareer?.isEmpty ?? true) ||
        (loadedReligion?.isEmpty ?? true) ||
        loadedVillage.isEmpty) {
      debugPrint('[CentreInteret] Étape 3: Chargement depuis ApiService...');
      try {
        final directCache = await ApiService.getUserData();
        if (directCache != null && directCache.isNotEmpty) {
          loadedCareer ??= (directCache['career'] ?? '').toString().trim();
          loadedReligion ??= (directCache['religion'] ?? '').toString().trim();
          loadedVillage =
              (directCache['village'] ?? directCache['ethnie'] ?? '')
                  .toString()
                  .trim();

          debugPrint(
            '[CentreInteret] ApiService cache career: $loadedCareer, religion: $loadedReligion, village: $loadedVillage',
          );

          // Si les valeurs sont vides, essayer d'extraire depuis interest
          if ((loadedCareer?.isEmpty ?? true) ||
              (loadedReligion?.isEmpty ?? true) ||
              loadedVillage.isEmpty) {
            final interestRaw =
                (directCache['interest'] ??
                        directCache['interests'] ??
                        directCache['center_of_interest'] ??
                        directCache['centre_of_interest'] ??
                        '')
                    .toString()
                    .trim();

            if (interestRaw.isNotEmpty) {
              debugPrint(
                '[CentreInteret] Extraction depuis interest: $interestRaw',
              );
              for (final part in interestRaw.split(RegExp(r'[;,/|\\n]'))) {
                final split = part.split(':');
                if (split.length > 1) {
                  final key = split[0].trim().toLowerCase();
                  final value = split.sublist(1).join(':').trim();
                  if ((loadedCareer?.isEmpty ?? true) &&
                      (key.contains('carri') || key.contains('career'))) {
                    loadedCareer = value;
                    debugPrint('[CentreInteret] Career extrait: $loadedCareer');
                  }
                  if ((loadedReligion?.isEmpty ?? true) &&
                      key.contains('relig')) {
                    loadedReligion = value;
                    debugPrint(
                      '[CentreInteret] Religion extraite: $loadedReligion',
                    );
                  }
                  if (loadedVillage.isEmpty &&
                      (key.contains('vill') || key.contains('ethn'))) {
                    loadedVillage = value;
                    debugPrint(
                      '[CentreInteret] Village/Ethnie extrait: $loadedVillage',
                    );
                  }
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[CentreInteret] Erreur chargement ApiService: $e');
      }
    }

    // Étape 4: Si pas de valeurs, utiliser AuthService.getProfile() comme dernière tentative
    if ((loadedCareer?.isEmpty ?? true) ||
        (loadedReligion?.isEmpty ?? true) ||
        loadedVillage.isEmpty) {
      debugPrint(
        '[CentreInteret] Étape 4: Chargement depuis AuthService.getProfile()...',
      );
      try {
        final profileResp = await AuthService.getProfile();
        if (profileResp['success'] == true &&
            profileResp['data'] is Map<String, dynamic>) {
          final data = profileResp['data'] as Map<String, dynamic>;

          loadedCareer ??= (data['career'] ?? '').toString().trim();
          loadedReligion ??= (data['religion'] ?? '').toString().trim();
          loadedVillage = (data['village'] ?? data['ethnie'] ?? '')
              .toString()
              .trim();

          debugPrint(
            '[CentreInteret] AuthService career: $loadedCareer, religion: $loadedReligion, village: $loadedVillage',
          );

          // Essayer d'extraire depuis interest si career/religion/village toujours vides
          if ((loadedCareer?.isEmpty ?? true) ||
              (loadedReligion?.isEmpty ?? true) ||
              loadedVillage.isEmpty) {
            final interestRaw =
                (data['interest'] ??
                        data['interests'] ??
                        data['center_of_interest'] ??
                        data['centre_of_interest'] ??
                        '')
                    .toString()
                    .trim();

            if (interestRaw.isNotEmpty) {
              debugPrint(
                '[CentreInteret] Extraction depuis interest: $interestRaw',
              );
              for (final part in interestRaw.split(RegExp(r'[;,/|\\n]'))) {
                final split = part.split(':');
                if (split.length > 1) {
                  final key = split[0].trim().toLowerCase();
                  final value = split.sublist(1).join(':').trim();
                  if ((loadedCareer?.isEmpty ?? true) &&
                      (key.contains('carri') || key.contains('career'))) {
                    loadedCareer = value;
                    debugPrint('[CentreInteret] Career extrait: $loadedCareer');
                  }
                  if ((loadedReligion?.isEmpty ?? true) &&
                      key.contains('relig')) {
                    loadedReligion = value;
                    debugPrint(
                      '[CentreInteret] Religion extraite: $loadedReligion',
                    );
                  }
                  if (loadedVillage.isEmpty &&
                      (key.contains('vill') || key.contains('ethn'))) {
                    loadedVillage = value;
                    debugPrint(
                      '[CentreInteret] Village/Ethnie extrait: $loadedVillage',
                    );
                  }
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[CentreInteret] Erreur chargement AuthService: $e');
      }
    }

    debugPrint('[CentreInteret] ===========================================');
    debugPrint('[CentreInteret] VALEURS FINALES CHARGÉES:');
    debugPrint('[CentreInteret] Career: "$loadedCareer"');
    debugPrint('[CentreInteret] Religion: "$loadedReligion"');
    debugPrint('[CentreInteret] Village: "$loadedVillage"');
    debugPrint('[CentreInteret] ===========================================');

    // Étape 5: Appliquer les valeurs chargées aux variables du formulaire
    if ((loadedCareer ?? '').isNotEmpty) {
      if (careerOptions.contains(loadedCareer)) {
        selectedCareer = loadedCareer!;
        debugPrint(
          '[CentreInteret] Career appliqué: $selectedCareer (option standard)',
        );
      } else {
        selectedCareer = 'Autre';
        otherCareer = loadedCareer!;
        debugPrint(
          '[CentreInteret] Career appliqué: $selectedCareer (Autre: $otherCareer)',
        );
      }
    }

    if ((loadedReligion ?? '').isNotEmpty) {
      if (religionOptions.contains(loadedReligion)) {
        selectedReligion = loadedReligion!;
        debugPrint(
          '[CentreInteret] Religion appliquée: $selectedReligion (option standard)',
        );
      } else {
        selectedReligion = 'Autre';
        otherReligion = loadedReligion!;
        debugPrint(
          '[CentreInteret] Religion appliquée: $selectedReligion (Autre: $otherReligion)',
        );
      }
    }

    // Appliquer aussi le village chargé
    if ((loadedVillage ?? '').isNotEmpty) {
      if (villageOptions.contains(loadedVillage)) {
        selectedVillage = loadedVillage!;
        debugPrint(
          '[CentreInteret] Village appliqué: $selectedVillage (option standard)',
        );
      } else {
        selectedVillage = 'Autre';
        otherVillage = loadedVillage!;
        debugPrint(
          '[CentreInteret] Village appliqué: $selectedVillage (Autre: $otherVillage)',
        );
      }
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, sheetSetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Centre d\'intérêt',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    SizedBox(height: 12),
                    Text('Carrière professionnelle'),
                    SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedCareer,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: careerOptions
                          .map(
                            (v) => DropdownMenuItem(value: v, child: Text(v)),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        sheetSetState(() {
                          selectedCareer = value;
                        });
                      },
                    ),
                    if (selectedCareer == 'Autre') ...[
                      SizedBox(height: 8),
                      TextField(
                        decoration: InputDecoration(
                          labelText: 'Autre carrière',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (value) {
                          otherCareer = value;
                        },
                      ),
                    ],
                    SizedBox(height: 16),
                    Text('Religion'),
                    SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedReligion,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: religionOptions
                          .map(
                            (v) => DropdownMenuItem(value: v, child: Text(v)),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        sheetSetState(() {
                          selectedReligion = value;
                        });
                      },
                    ),
                    if (selectedReligion == 'Autre') ...[
                      SizedBox(height: 8),
                      TextField(
                        decoration: InputDecoration(
                          labelText: 'Autre religion',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (value) {
                          otherReligion = value;
                        },
                      ),
                    ],
                    SizedBox(height: 16),
                    // Text('Ethnie / Village'),
                    Text('Ethnie'),
                    SizedBox(height: 8),
                    // CORRECTION: Ajouter un champ de recherche pour les ethnies
                    _buildSearchableDropdown(
                      value: selectedVillage,
                      options: villageOptions,
                      label: 'Rechercher une ethnie...',
                      onChanged: (value) {
                        if (value == null) return;
                        sheetSetState(() {
                          selectedVillage = value;
                        });
                      },
                    ),
                    SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final careerValue = selectedCareer == 'Autre'
                                    ? otherCareer.trim()
                                    : selectedCareer;
                                final religionValue =
                                    selectedReligion == 'Autre'
                                    ? otherReligion.trim()
                                    : selectedReligion;

                                if (careerValue.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Veuillez renseigner votre carrière.',
                                      ),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }

                                if (religionValue.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Veuillez renseigner votre religion.',
                                      ),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }

                                sheetSetState(() {
                                  isSaving = true;
                                });

                                // Construire le texte d'intérêt avec le village
                                final villageValue = selectedVillage;

                                final interestParts = <String>[];
                                interestParts.add('Carrière: $careerValue');
                                interestParts.add('Religion: $religionValue');
                                if (villageValue.isNotEmpty) {
                                  interestParts.add('Village: $villageValue');
                                }
                                final interestText = interestParts.join('; ');

                                debugPrint(
                                  '[CentreInteret] Sauvegarde - career: $careerValue, religion: $religionValue, village: $villageValue',
                                );

                                try {
                                  // =====================================================================
                                  // CORRECTION COMPLÈTE: Sauvegarder dans le bon ordre pour garantir la persistance
                                  // =====================================================================

                                  // 1. Sauvegarder localement en premier (SharedPreferences) - C'est la source la plus fiable
                                  await _saveLastCareerReligion(
                                    career: careerValue,
                                    religion: religionValue,
                                    village: villageValue,
                                    ethnie: villageValue,
                                  );
                                  debugPrint(
                                    '[CentreInteret] Étape 1: SharedPreferences sauvegardé',
                                  );

                                  // 2. Sauvegarder sur le serveur via UserService (API + Firestore)
                                  await UserService.updateProfile({
                                    'interest': interestText,
                                    'interests': interestText,
                                    'center_of_interest': interestText,
                                    'centre_of_interest': interestText,
                                    'career': careerValue,
                                    'religion': religionValue,
                                    'village': villageValue,
                                    'ethnie': villageValue,
                                  });
                                  debugPrint(
                                    '[CentreInteret] Étape 2: UserService.updateProfile terminé',
                                  );

                                  // 3. Sauvegarder aussi dans Firestore pour la persistance locale
                                  try {
                                    await FirestoreSocialService.updateProfileFields(
                                      {
                                        'interest': interestText,
                                        'career': careerValue,
                                        'religion': religionValue,
                                        'village': villageValue,
                                        'ethnie': villageValue,
                                      },
                                    );
                                    debugPrint(
                                      '[CentreInteret] Étape 3: Firestore mis à jour',
                                    );
                                  } catch (e) {
                                    debugPrint(
                                      '[CentreInteret] Erreur Firestore: $e',
                                    );
                                  }

                                  // 4. Mettre à jour le cache ApiService
                                  try {
                                    final cached =
                                        await ApiService.getUserData();
                                    final updatedCache = <String, dynamic>{
                                      'interest': interestText,
                                      'career': careerValue,
                                      'religion': religionValue,
                                      'village': villageValue,
                                      'ethnie': villageValue,
                                    };
                                    if (cached != null) {
                                      for (final key in cached.keys) {
                                        if (!updatedCache.containsKey(key)) {
                                          updatedCache[key] = cached[key];
                                        }
                                      }
                                    }
                                    await ApiService.saveUserData(updatedCache);
                                    debugPrint(
                                      '[CentreInteret] Étape 4: Cache ApiService mis à jour',
                                    );
                                  } catch (e) {
                                    debugPrint(
                                      '[CentreInteret] Erreur cache ApiService: $e',
                                    );
                                  }

                                  await _saveInterestToCustomList(careerValue);
                                  await _saveInterestToCustomList(
                                    religionValue,
                                  );

                                  _homeKey.currentState
                                      ?.refreshCustomInterests();
                                  _homeKey.currentState?.refreshUsers();

                                  // =====================================================================
                                  // CORRECTION COMPLÈTE - Afficher le message et fermer correctement
                                  // =====================================================================

                                  // 1. Fermer d'abord le bottom sheet
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                  }

                                  // 2. Attendre un court instant pour permettre au bottom sheet de se fermer
                                  await Future.delayed(
                                    Duration(milliseconds: 300),
                                  );

                                  // 3. Forcer un petit délai supplémentaire pour garantir que SharedPreferences
                                  // a terminé l'écriture (éviter la race condition)
                                  await Future.delayed(
                                    Duration(milliseconds: 200),
                                  );

                                  // 4. Maintenant afficher le SnackBar avec le contexte principal
                                  if (mounted) {
                                    // Recharger l'écran de profil pour afficher les nouvelles données
                                    // IMPORTANT: Créer un nouveau ProfileScreen pour forcer le rechargement
                                    setState(() {
                                      _screens[2] = ProfileScreen();
                                    });

                                    // Afficher le message de succès
                                    ScaffoldMessenger.of(
                                      this.context,
                                    ).showSnackBar(
                                      SnackBar(
                                        content: Row(
                                          children: [
                                            Icon(
                                              Icons.check_circle,
                                              color: Colors.white,
                                            ),
                                            SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Centre d\'intérêt enregistré avec succès!',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        backgroundColor: Colors.green,
                                        duration: Duration(seconds: 2),
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  debugPrint(
                                    'Erreur sauvegarde centre interet: $e',
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Row(
                                          children: [
                                            Icon(
                                              Icons.error_outline,
                                              color: Colors.white,
                                            ),
                                            SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Erreur: ${e.toString()}',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        backgroundColor: Colors.red,
                                        duration: Duration(seconds: 3),
                                      ),
                                    );
                                  }
                                } finally {
                                  if (context.mounted) {
                                    sheetSetState(() => isSaving = false);
                                  }
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text('Enregistrer'),
                        ),
                      ),
                    ),
                    SizedBox(height: 14),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPinkCircleAssetIcon(
    String assetPath, {
    double circleSize = 32,
    double iconSize = 18,
  }) {
    final circleColor = AppColors.primary;

    return Container(
      width: circleSize,
      height: circleSize,
      decoration: BoxDecoration(color: circleColor, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Image.asset(
        assetPath,
        width: iconSize,
        height: iconSize,
        color: Colors.white,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder: (_, __, ___) => Icon(
          Icons.image_not_supported,
          color: Colors.white,
          size: iconSize,
        ),
      ),
    );
  }

  // CORRECTION: Méthode pour créer un dropdown searchable pour les ethnies
  Widget _buildSearchableDropdown({
    required String value,
    required List<String> options,
    required String label,
    required void Function(String?) onChanged,
  }) {
    final searchController = TextEditingController(text: value);

    return StatefulBuilder(
      builder: (context, setState) {
        final filteredOptions = options
            .where(
              (opt) => opt.toLowerCase().contains(
                searchController.text.toLowerCase(),
              ),
            )
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: searchController,
              decoration: InputDecoration(
                hintText: label,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (text) {
                setState(() {});
              },
            ),
            if (searchController.text.isNotEmpty && filteredOptions.isNotEmpty)
              Container(
                constraints: BoxConstraints(maxHeight: 150),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: filteredOptions.length,
                  itemBuilder: (context, index) {
                    final option = filteredOptions[index];
                    return ListTile(
                      title: Text(option),
                      onTap: () {
                        searchController.text = option;
                        onChanged(option);
                        setState(() {});
                      },
                    );
                  },
                ),
              ),
            if (searchController.text.isNotEmpty && filteredOptions.isEmpty)
              Container(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Aucune ethnie trouvée',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPinkCircleIcon(
    IconData icon, {
    double circleSize = 32,
    double iconSize = 18,
  }) {
    return Container(
      width: circleSize,
      height: circleSize,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: Colors.white),
    );
  }

  Widget _buildNotificationItem({
    required IconData icon,

    required String title,

    required String subtitle,

    required String time,

    required Color color,
  }) {
    return AnimatedContainer(
      duration: Duration(milliseconds: 300),

      margin: EdgeInsets.only(bottom: 12),

      padding: EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(14),

        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.1),

            blurRadius: 10,

            offset: Offset(0, 4),
          ),
        ],

        border: Border.all(color: color.withOpacity(0.2)),
      ),

      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(10),

            decoration: BoxDecoration(
              color: color.withOpacity(0.1),

              shape: BoxShape.circle,
            ),

            child: Icon(icon, color: color),
          ),

          SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  title,

                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),

                SizedBox(height: 4),

                Text(subtitle, style: TextStyle(color: Colors.grey[600])),
              ],
            ),
          ),

          Text(time, style: TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
    );
  }

  Future<void> _showNotificationDetails(_NotificationView n) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            n.title.isEmpty ? 'Notification' : n.title,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Text(
              n.message.isEmpty ? 'Aucun detail.' : n.message,
              style: TextStyle(fontSize: 15),
            ),
          ),
          actions: [
            if (n.isLocal && n.user != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) {
                        // Rechercher l'utilisateur complet dans la liste _users pour obtenir le texte Gemini
                        final homeState = _homeKey.currentState;
                        final matches = homeState?.getMatches() ?? [];
                        final hasMatch = matches.any(
                          (m) => m.partner.id == n.user!.id,
                        );
                        // Utiliser l'utilisateur de _users si disponible pour avoir le texte Gemini
                        final fullUser = homeState?.getUserById(n.user!.id);
                        final userToShow = fullUser ?? n.user!;
                        return PublicProfileScreen(
                          user: userToShow,
                          hasMatch: hasMatch,
                        );
                      },
                    ),
                  );
                },
                child: Text('Voir profil'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Fermer'),
            ),
          ],
        );
      },
    );
  }

  void _showInvitationsSheet() {
    final homeState = _homeKey.currentState;
    if (homeState != null) {
      homeState.showInvitationsSheet();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => InvitationsScreen(showUsersTab: false)),
    );
  }
}

class _NotificationView {
  final int id;

  final String title;

  final String message;

  final String type;

  final bool isRead;

  final Map<String, dynamic>? data;

  final String createdAt;

  final bool isLocal;

  final UserSummary? user;

  _NotificationView({
    required this.id,

    required this.title,

    required this.message,

    required this.type,

    required this.isRead,

    required this.createdAt,

    this.data,

    this.isLocal = false,

    this.user,
  });

  factory _NotificationView.fromApp(AppNotification n) {
    return _NotificationView(
      id: n.id,

      title: n.title,

      message: n.message,

      type: n.type,

      isRead: n.isRead,

      createdAt: n.createdAt,

      data: n.data,
    );
  }

  factory _NotificationView.fromSentInvitation(Invitation inv) {
    final name = '${inv.toUser.firstName} ${inv.toUser.lastName}'.trim();

    return _NotificationView(
      id: 0,

      title: 'Invitation envoyee',

      message: name.isNotEmpty ? 'A $name' : 'Invitation envoyee',

      type: 'sent_invitation',

      isRead: true,

      createdAt: '',

      isLocal: true,

      user: inv.toUser,
    );
  }
}

class HomeContent extends StatefulWidget {
  HomeContent({super.key});

  @override
  State<HomeContent> createState() => _HomeContentState();
}

class _TopLoveUser {
  final UserSummary user;
  final int count;

  _TopLoveUser({required this.user, required this.count});
}

class _AgeRangeOption {
  final String label;
  final int min;
  final int max;

  const _AgeRangeOption({
    required this.label,
    required this.min,
    required this.max,
  });

  bool contains(int age) => age >= min && age <= max;
}

class _HomeContentState extends State<HomeContent>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const String _welcomeHiddenKey = 'home_welcome_hidden';
  bool _loadingUsers = false;

  List<UserSummary> _users = [];
  bool _showUserSearch = false;

  // Variables pour les Stories
  List<StoryGroup> _storyGroups = [];
  bool _loadingStories = false;
  int? _currentUserIdFromStory;
  String? _currentUserProfileImageUrlForStory;
  String? _currentUserFirstNameForStory;
  List<AdminInfo> _adminInfos = [];
  String _userSearchQuery = '';
  bool _dismissedSearchEmptyCard = false;
  final TextEditingController _userSearchController = TextEditingController();
  String _selectedInterestFilter = 'Tous';
  // Modification pour supporter la sélection multiple
  Set<String> _selectedCareerFilters = {'Tous'};
  Set<String> _selectedReligionFilters = {'Tous'};
  Set<String> _selectedEthnieFilters = {'Tous'};
  String _selectedAgeRangeLabel = 'Toutes les tranches';
  Map<int, Map<String, String>> _userFilterDataById = {};
  List<String> _customInterestOptions = [];
  static const List<String> _interestOptions = [
    'Sport',
    'Religion',
    'Musique',
    'Cinema',
    'Voyage',
    'Lecture',
    'Cuisine',
    'Technologie',
    'Art',
    'Mode',
    'Jeux video',
    'Fitness',
  ];
  static const List<_AgeRangeOption> _ageRangeOptions = [
    _AgeRangeOption(label: '18 - 25 ans', min: 18, max: 25),
    _AgeRangeOption(label: '26 - 30 ans', min: 26, max: 30),
    _AgeRangeOption(label: '31 - 35 ans', min: 31, max: 35),
    _AgeRangeOption(label: '36 - 40 ans', min: 36, max: 40),
    _AgeRangeOption(label: '41 - 50 ans', min: 41, max: 50),
    _AgeRangeOption(label: '51 ans et plus', min: 51, max: 120),
  ];

  // Liste statique complète des filtres - afficher TOUTES les options
  static const List<String> _allCareerOptions = [
    'Tous',
    'Étudiant',
    'Salarié',
    'Entrepreneur',
    'Fonctionnaire',
    'Cadre',
    'Profession libérale',
    'Chef d\'entreprise',
    'Artisan',
    'Commerçant',
    'Agriculteur',
    'Retraité',
    'Sans emploi',
    'Autre',
  ];

  static const List<String> _allReligionOptions = [
    'Tous',
    'Chrétien',
    'Catholique',
    'Protestant',
    'Orthodoxe',
    'Musulman',
    'Sunnite',
    'Chiite',
    'Juif',
    'Bouddhiste',
    'Hindouiste',
    'Athée',
    'Agnostique',
    'Autre',
  ];

  static const List<String> _allEthnieOptions = [
    'Tous',
    'Bamileke',
    'Bassa',
    'Ewondo',
    'Boulou',
    'Douala',
    'Bamoun',
    'Tikar',
    'Nso (Banso)',
    'Kom',
    'Bali',
    'Fang',
    'Bakweri',
    'Peul',
    'Haoussa',
    'Kanuri',
    'Mandara',
    'Arabe',
    'Gbaya',
    'Mbum',
    'Baka',
    'Bagyeli',
    'Autre',
  ];

  List<Invitation> _sentInvitations = [];

  List<Invitation> _receivedInvitations = [];

  bool _loadingOnline = false;

  List<Friend> _onlineFriends = [];

  List<Friend> _friendsAll = [];

  int? _currentUserId;

  String? _currentUserGender;

  bool _loadingMatches = false;

  List<MatchScore> _matches = [];
  List<_TopLoveUser> _topLovechecks = [];

  // Getter public pour accéder aux matches depuis _HomeScreenState
  List<MatchScore> getMatches() => _matches;

  // Getter public pour accéder aux utilisateurs depuis _HomeScreenState
  List<UserSummary> getUsers() => _users;

  // Méthode publique pour obtenir un utilisateur par ID
  UserSummary? getUserById(int id) {
    try {
      return _users.firstWhere((u) => u.id == id);
    } catch (_) {
      return null;
    }
  }

  final Set<int> _completedMatchIds = {};
  final Set<int> _completedPartnerIds = {};

  bool _autoOpenedMatch = false;

  final Set<int> _dismissedMatchIds = {};

  bool _promoShown = false;

  bool _invitePopupShown = false;
  bool _profileCompleted = false;
  bool _profileStatusLoaded = false;
  final Set<int> _shownMatchResultIds = {};
  bool _matchResultOpen = false;
  String? _currentUserName;
  String? _currentUserProfileUrl;

  late AnimationController _waveController;

  late Animation<double> _waveAnimation;
  late AnimationController _celebrateController;
  late Animation<double> _celebratePulse;
  late AnimationController _cardInfoController;
  late Animation<double> _cardInfoAnimation;
  late final ScrollController _homeScrollController;
  late final PageController _usersSliderController;
  late final PageController _welcomePageController;
  static const int _usersLoopBase = 10000;
  int _welcomePageIndex = 0;
  bool _hasScrolledBackground = false;
  bool _showUsersWindow = true;
  bool _showWelcomeCard = true;
  final GlobalKey _welcomeCardKey = GlobalKey();
  final GlobalKey _storiesRowKey = GlobalKey();
  final GlobalKey _onlineFriendsLabelKey = GlobalKey();
  double _usersOverlayTop = 0;
  WebSocketChannel? _presenceChannel;
  Timer? _onlineRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _usersSliderController = PageController(
      viewportFraction: 1.0,
      initialPage: _usersLoopBase,
    );
    _homeScrollController = ScrollController();
    _homeScrollController.addListener(() {
      if (_homeScrollController.offset > 10 && !_hasScrolledBackground) {
        setState(() {
          _hasScrolledBackground = true;
        });
      }
    });
    _welcomePageController = PageController(viewportFraction: 1.0);
    _restoreWelcomeCardState();
    _loadCustomInterests();

    _loadUsers();

    _loadStories();
    _loadAdminInfos();

    _loadOnlineUsers();

    _loadMatches();
    _loadProfileStatus();
    _connectPresence();
    FirestoreSocialService.setMyPresence(true);
    _onlineRefreshTimer = Timer.periodic(Duration(seconds: 25), (_) {
      if (!mounted) return;
      FirestoreSocialService.setMyPresence(true);
      _loadOnlineUsers();
      if (!_loadingMatches) {
        _loadMatches();
      }
    });

    _loadNotificationsForAutoOpen();

    _waveController = AnimationController(
      vsync: this,

      duration: Duration(seconds: 2),
    )..repeat(reverse: true);

    _waveAnimation = Tween<double>(begin: -0.5, end: 0.5).animate(
      CurvedAnimation(parent: _waveController, curve: Curves.easeInOut),
    );

    _celebrateController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 1200),
    );
    _celebratePulse = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _celebrateController, curve: Curves.easeInOut),
    );

    _cardInfoController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 800),
    );
    _cardInfoAnimation = Tween<double>(begin: 1.0, end: 1.0).animate(
      CurvedAnimation(parent: _cardInfoController, curve: Curves.easeOut),
    );

    // CORRECTION: Définir immédiatement la valeur de l'animation à 1.0
    // pour afficher immédiatement le nom, le bouton LoveCheck et le texte
    // Le problème était que l'animation prenait du temps pour démarrer
    // même avec begin: 1.0, car le contrôleur n'atteint pas la valeur finale
    // immédiatement lors du premier build
    _cardInfoController.value = 1.0;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncUsersOverlayTop();
      _maybeShowPromo();
    });
  }

  Future<void> _loadCustomInterests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList('custom_interests') ?? [];
      if (!mounted) return;
      setState(() {
        _customInterestOptions = stored
            .where((v) => v.trim().isNotEmpty)
            .toList();
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _onlineRefreshTimer?.cancel();
    _presenceChannel?.sink.close();
    _userSearchController.dispose();
    _waveController.dispose();
    _celebrateController.dispose();
    _cardInfoController.dispose();
    _homeScrollController.dispose();
    _usersSliderController.dispose();
    _welcomePageController.dispose();

    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      FirestoreSocialService.setMyPresence(true);
      _loadOnlineUsers();
      _connectPresence();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      FirestoreSocialService.setMyPresence(false);
    }
  }

  void _showPromoPopup() {
    showGeneralDialog(
      context: context,

      barrierDismissible: true,

      barrierLabel: 'questionnaire',

      barrierColor: Colors.black.withOpacity(0.45),

      transitionDuration: Duration(milliseconds: 350),

      pageBuilder: (context, animation, secondaryAnimation) {
        return Center(
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),

            title: Text(
              'Questionnaire Love Match',

              style: TextStyle(
                color: AppColors.primaryDark,
                fontWeight: FontWeight.bold,
              ),
            ),

            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,

                children: [
                  Container(
                    width: 56,

                    height: 56,

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(
                      Icons.favorite_rounded,
                      color: AppColors.primary,
                      size: 30,
                    ),
                  ),

                  SizedBox(height: 12),

                  Text(
                    'Remplissez le questionnaire pour comparer vos reponses avec celles de votre partenaire. Cela permet d\'evaluer votre compatibilite avant d\'envoyer une invitation.',

                    textAlign: TextAlign.center,

                    style: TextStyle(fontSize: 15),
                  ),
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),

                child: Text('Annuler', style: TextStyle(color: Colors.grey)),
              ),

              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);

                  Navigator.pushNamed(context, '/user-questions');
                },

                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,

                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),

                child: Text('Remplir le formulaire'),
              ),
            ],
          ),
        );
      },

      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        );

        return FadeTransition(
          opacity: animation,

          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1.0).animate(curved),

            child: child,
          ),
        );
      },
    );
  }

  Future<void> refreshMatches() async {
    await _loadMatches();
  }

  Future<void> refreshUsers() async {
    await _loadUsers();
  }

  Future<void> refreshCustomInterests() async {
    await _loadCustomInterests();
  }

  Future<void> _onPullToRefresh() async {
    await Future.wait([
      _loadUsers(),
      _loadOnlineUsers(),
      _loadMatches(),
      _loadProfileStatus(),
      _loadAdminInfos(),
    ]);
  }

  Future<void> _loadAdminInfos() async {
    try {
      final infos = await FirestoreSocialService.getAdminInfos();
      if (!mounted) return;
      setState(() {
        _adminInfos = infos;
        if (_welcomePageIndex >= _welcomePagesCount()) {
          _welcomePageIndex = 0;
        }
      });
    } catch (_) {}
  }

  int _welcomePagesCount() {
    return _activeAdminInfos().length + 1 + 4;
  }

  List<AdminInfo> _activeAdminInfos() {
    if (_adminInfos.isEmpty) return [];
    final now = DateTime.now();
    return _adminInfos.where((info) {
      if (info.expiresAt.isEmpty) return true;
      final dt = DateTime.tryParse(info.expiresAt);
      if (dt == null) return true;
      return dt.isAfter(now);
    }).toList();
  }

  List<Invitation> get sentInvitations => _sentInvitations;

  List<Invitation> get receivedInvitations => _receivedInvitations;

  bool canAccessChat() {
    if (_friendsAll.isEmpty) return true;

    return _friendsAll.any((f) => f.canChat);
  }

  // Méthode publique pour définir la requête de recherche depuis l'extérieur
  void setSearchQuery(String query) {
    setState(() {
      _userSearchQuery = query;
      _dismissedSearchEmptyCard = false;
      _showUserSearch = true;
      // Ouvrir le card des utilisateurs lors d'une recherche
      _showUsersWindow = true;
    });
  }

  // Méthode publique pour effacer la recherche
  void clearSearch() {
    setState(() {
      _userSearchQuery = '';
      _dismissedSearchEmptyCard = false;
      _showUserSearch = false;
    });
  }

  Future<void> _loadUsers() async {
    if (!mounted) return;
    if (_loadingUsers) return;
    setState(() => _loadingUsers = true);

    List<UserSummary> loadedUsers = [];
    Map<int, Map<String, String>> loadedFilterData = {};
    Map<String, dynamic> loadedInvitations = {
      'sent': <Invitation>[],
      'received': <Invitation>[],
    };

    try {
      final users = await UserService.getUsers();
      loadedUsers = users;

      if (!mounted) return;
      setState(() {
        _users = loadedUsers;
      });
    } catch (_) {
      // Ignore errors; show skeleton and fallback
    }

    try {
      final apiUsers = await UserService.getUsersFromApi().timeout(
        Duration(seconds: 10),
        onTimeout: () => <Map<String, dynamic>>[],
      );
      final adminIds = <int>{};
      final interestById = <int, String>{};
      final geminiPersonalityById = <int, String>{};
      final filterDataById = <int, Map<String, String>>{};

      final activeApiUsers = apiUsers.where((u) {
        final isDeleted = u['is_deleted'] == true;
        final isActive = u['is_active'];
        return !isDeleted && isActive != false;
      }).toList();

      for (final u in activeApiUsers) {
        final id = (u['id'] is int)
            ? u['id'] as int
            : int.tryParse(u['id']?.toString() ?? '');
        if (id == null) continue;
        final role = (u['role'] ?? u['profile_mode'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final isAdminFlag =
            u['is_admin'] == true ||
            u['admin'] == true ||
            u['is_super_admin'] == true;
        if (isAdminFlag ||
            role == 'admin' ||
            role == 'super_admin' ||
            role == 'superadmin') {
          adminIds.add(id);
        }
        final interest = _extractInterestFromMap(u);
        if (interest != null && interest.isNotEmpty) {
          interestById[id] = interest;
        }
        // Extraire le texte de personnalité généré par Gemini
        final geminiPersonality = _extractGeminiPersonalityFromMap(u);
        if (geminiPersonality != null && geminiPersonality.isNotEmpty) {
          geminiPersonalityById[id] = geminiPersonality;
        }
        final career = _pickFirstNonEmpty(u, [
          'career',
          'profession',
          'centre_professionnel',
        ]);
        final religion = _pickFirstNonEmpty(u, ['religion']);
        final ethnie = _pickFirstNonEmpty(u, ['ethnie', 'village']);
        final structuredInterest = _extractStructuredInterestForFilters(u);
        final parsedStructured = _parseInterestFields(structuredInterest);
        final resolvedCareer = career.isNotEmpty
            ? career
            : (parsedStructured['career'] ?? '');
        final resolvedReligion = religion.isNotEmpty
            ? religion
            : (parsedStructured['religion'] ?? '');
        final resolvedEthnie = ethnie.isNotEmpty
            ? ethnie
            : (parsedStructured['ethnie'] ?? '');
        final birthDateRaw = _pickFirstNonEmpty(u, [
          'birth_date',
          'date_of_birth',
          'birth_year',
          'year_of_birth',
        ]);
        var birthYear = '';
        if (birthDateRaw.isNotEmpty) {
          final yearMatch = RegExp(r'(\d{4})').firstMatch(birthDateRaw);
          if (yearMatch != null) {
            birthYear = yearMatch.group(1) ?? '';
          }
        }
        filterDataById[id] = {
          'career': resolvedCareer,
          'religion': resolvedReligion,
          'ethnie': resolvedEthnie,
          'birthYear': birthYear,
          'interestRaw': structuredInterest,
        };
      }
      final mergedUsers = loadedUsers.map((u) {
        final interest = interestById[u.id] ?? u.interest;
        final geminiPersonalityText =
            geminiPersonalityById[u.id] ?? u.geminiPersonalityText;
        if (interest == null || interest.isEmpty) return u;
        return UserSummary(
          id: u.id,
          email: u.email,
          firstName: u.firstName,
          lastName: u.lastName,
          gender: u.gender,
          profileImageUrl: u.profileImageUrl,
          coverImageUrl: u.coverImageUrl,
          isOnline: u.isOnline,
          isVerified: u.isVerified,
          interest: interest,
          geminiPersonalityText: geminiPersonalityText,
        );
      }).toList();
      loadedUsers = mergedUsers;
      loadedUsers = loadedUsers.where((u) => !adminIds.contains(u.id)).toList();
      loadedFilterData = filterDataById;
      debugPrint(
        '[FILTER] API users=${apiUsers.length}, loadedUsers=${loadedUsers.length}, filterData=${loadedFilterData.length}',
      );
      for (final user in loadedUsers.take(8)) {
        final filterData =
            loadedFilterData[user.id] ?? const <String, String>{};
        debugPrint(
          '[FILTER] user=${user.id} ${user.firstName} ${user.lastName} gender=${user.gender} interest="${user.interest ?? ''}" career="${filterData['career'] ?? ''}" religion="${filterData['religion'] ?? ''}" ethnie="${filterData['ethnie'] ?? ''}" birthYear="${filterData['birthYear'] ?? ''}" raw="${filterData['interestRaw'] ?? ''}"',
        );
      }
    } catch (_) {
      // Ignore API update failure
    }

    try {
      loadedInvitations = await UserService.getInvitations();
    } catch (_) {
      loadedInvitations = {'sent': <Invitation>[], 'received': <Invitation>[]};
    }

    loadedUsers = loadedUsers.where((u) => !_looksLikeAdminUser(u)).toList();

    if (!mounted) return;
    setState(() {
      _users = loadedUsers;
      _userFilterDataById = loadedFilterData;
      _sentInvitations = loadedInvitations['sent'];
      _receivedInvitations = loadedInvitations['received'];
      _loadingUsers = false;
    });

    // Précharger avatars pour affichage instantané
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final user in _users.take(12)) {
        final url = _resolveAvatarUrl(user.profileImageUrl);
        if (url != null && url.isNotEmpty) {
          precacheImage(NetworkImage(url), context);
        }
      }
    });

    _loadNotificationsForAutoOpen();
    _maybeShowInvitationPopup();
  }

  bool _looksLikeAdminUser(UserSummary user) {
    final email = user.email.toLowerCase().trim();
    final first = user.firstName.toLowerCase().trim();
    final last = user.lastName.toLowerCase().trim();
    if (email == 'admin@gmail.com') return true;
    if (first == 'admin' || last == 'admin') return true;
    if (email.startsWith('admin@') || email.contains('.admin@')) return true;
    return false;
  }

  Future<void> _loadStories() async {
    setState(() => _loadingStories = true);

    debugPrint('[STORIES] Début du chargement des stories...');

    try {
      // Charger le profil de l'utilisateur actuel
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        _currentUserIdFromStory = (data['id'] as num?)?.toInt();
        _currentUserGender = data['gender']?.toString();
        _currentUserProfileImageUrlForStory =
            (data['profile_image_url'] ?? data['profile_image'])?.toString();
        _currentUserFirstNameForStory = data['first_name']?.toString();
      }

      debugPrint('[STORIES] Chargement des stories depuis l\'API...');

      // Charger les stories avec un timeout
      final stories = await UserService.getStories().timeout(
        Duration(seconds: 10),
        onTimeout: () {
          debugPrint('[STORIES] Timeout lors du chargement des stories');
          return <StoryGroup>[];
        },
      );

      debugPrint('[STORIES] Stories reçues: ${stories.length} groupes');

      if (!mounted) return;

      // Afficher toutes les stories (y compris celle de l'utilisateur actuel)
      // mais filtrer par genre pour les autres utilisateurs
      final filteredStories = stories.where((group) {
        // Toujours inclure notre propre story
        if (group.user.id == _currentUserIdFromStory) return true;

        // Filtrer les autres par genre (les hommes voient les stories des femmes et vice versa)
        final otherGender = group.user.gender;
        if (_currentUserGender == null || otherGender == null) return true;
        return _isOppositeGender(otherGender);
      }).toList();

      debugPrint(
        '[STORIES] Stories après filtrage: ${filteredStories.length} groupes',
      );

      setState(() {
        _storyGroups = filteredStories;
        _loadingStories = false;
      });

      debugPrint('[STORIES] Chargement terminé avec succès');
    } catch (e, stackTrace) {
      debugPrint('[STORIES] Erreur lors du chargement: $e');
      debugPrint('[STORIES] Stack trace: $stackTrace');
      if (mounted) {
        setState(() => _loadingStories = false);
      }
    }
  }

  Future<void> _loadMatches() async {
    setState(() => _loadingMatches = true);

    try {
      final matches = await UserService.getMatches();

      if (!mounted) return;

      _completedMatchIds.clear();
      _completedPartnerIds.clear();

      final latestUsersById = <int, UserSummary>{
        for (final u in _users) u.id: u,
      };

      for (final m in matches) {
        if (m.completedForUser) {
          final partnerId = m.partner.id;
          if (partnerId == 0) continue;
          if (!latestUsersById.containsKey(partnerId)) continue;
          _completedMatchIds.add(m.id);
          _completedPartnerIds.add(partnerId);
        }
      }

      final topLovechecks = _buildTopLovechecks(matches);

      setState(() {
        _matches = matches;
        _topLovechecks = topLovechecks;
        _loadingMatches = false;
      });

      _maybeShowInvitationPopup();
      _maybeShowMatchResults();
    } catch (_) {
      if (mounted) {
        setState(() => _loadingMatches = false);
      }
    }
  }

  List<_TopLoveUser> _buildTopLovechecks(List<MatchScore> matches) {
    if (matches.isEmpty) return [];
    final completed = matches.where((m) => m.completedForUser).toList();
    final source = completed.isNotEmpty ? completed : matches;
    final Map<int, _TopLoveUser> grouped = {};
    final latestUsersById = <int, UserSummary>{for (final u in _users) u.id: u};

    for (final m in source) {
      final id = m.partner.id;
      if (id == 0) continue;
      final latest = latestUsersById[id];
      if (latest == null) continue;
      final partner = latest;
      final hasValidName =
          partner.firstName.isNotEmpty || partner.lastName.isNotEmpty;
      if (!hasValidName) continue;
      final existing = grouped[id];
      if (existing == null) {
        grouped[id] = _TopLoveUser(user: partner, count: 1);
      } else {
        grouped[id] = _TopLoveUser(user: partner, count: existing.count + 1);
      }
    }

    final list = grouped.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.take(12).toList();
  }

  Future<void> _loadOnlineUsers() async {
    setState(() => _loadingOnline = true);

    try {
      final friends = await UserService.getFriends();
      final users = await UserService.getUsers();

      final profile = await AuthService.getProfile();

      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;

        _currentUserId = (data['id'] as num?)?.toInt();

        _currentUserGender = data['gender']?.toString();
        _currentUserName =
            '${(data['first_name'] ?? '').toString()} ${(data['last_name'] ?? '').toString()}'
                .trim();
        _currentUserProfileUrl =
            (data['profile_image_url'] ?? data['profile_image'])?.toString();
      }

      if (mounted) {
        setState(() {
          final sortedUsers =
              users
                  .where((u) => _isOppositeGender(u.gender))
                  .where(
                    (u) => _currentUserId == null || u.id != _currentUserId,
                  )
                  .toList()
                ..sort((a, b) {
                  if (a.isOnline == b.isOnline) return 0;
                  return a.isOnline ? -1 : 1;
                });

          final mixedFriends = sortedUsers
              .map(
                (u) => Friend(
                  id: u.id,
                  email: u.email,
                  firstName: u.firstName,
                  lastName: u.lastName,
                  gender: u.gender,
                  profileImageUrl: u.profileImageUrl,
                  coverImageUrl: u.coverImageUrl,
                  scoreGlobal: null,
                  isOnline: u.isOnline,
                  canChat: false,
                ),
              )
              .toList();

          _onlineFriends = mixedFriends;

          _friendsAll = friends;

          _loadingOnline = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingOnline = false);
      }
    }
  }

  String? _normalizeGender(String? value) {
    if (value == null) return null;

    final v = value.toLowerCase().trim();

    if (v.startsWith('f')) return 'female';

    if (v.startsWith('w')) return 'female';

    if (v.contains('femme')) return 'female';

    if (v.startsWith('m')) return 'male';

    if (v.contains('homme')) return 'male';

    if (v.contains('mascul')) return 'male';

    return v.isEmpty ? null : v;
  }

  bool _isOppositeGender(String? otherGender) {
    final me = _normalizeGender(_currentUserGender);

    final other = _normalizeGender(otherGender);

    if (me == null || other == null) return true;

    return me != other;
  }

  void toggleSearchBar() {
    if (!mounted) return;
    setState(() {
      _showUserSearch = !_showUserSearch;
      if (!_showUserSearch) {
        _userSearchController.clear();
        _userSearchQuery = '';
      }
    });
  }

  bool _matchesUserSearch(UserSummary user) {
    final query = _userSearchQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    final fullName = '${user.firstName} ${user.lastName}'.toLowerCase();
    final email = user.email.toLowerCase();
    return fullName.contains(query) || email.contains(query);
  }

  String _norm(String value) {
    var normalized = EncodingHelper.fixEncoding(value).trim().toLowerCase();
    const replacements = <String, String>{
      'à': 'a',
      'á': 'a',
      'â': 'a',
      'ä': 'a',
      'ã': 'a',
      'å': 'a',
      'ç': 'c',
      'è': 'e',
      'é': 'e',
      'ê': 'e',
      'ë': 'e',
      'ì': 'i',
      'í': 'i',
      'î': 'i',
      'ï': 'i',
      'ñ': 'n',
      'ò': 'o',
      'ó': 'o',
      'ô': 'o',
      'ö': 'o',
      'õ': 'o',
      'ù': 'u',
      'ú': 'u',
      'û': 'u',
      'ü': 'u',
      'ý': 'y',
      'ÿ': 'y',
      'œ': 'oe',
      'æ': 'ae',
    };
    replacements.forEach((from, to) {
      normalized = normalized.replaceAll(from, to);
    });
    normalized = normalized.replaceAll(RegExp(r'\s+'), ' ');
    return normalized;
  }

  bool _valueMatchesFilter(String userValue, String filterValue) {
    final normalizedUser = _norm(userValue);
    final normalizedFilter = _norm(filterValue);
    if (normalizedUser.isEmpty || normalizedFilter.isEmpty) return false;
    return normalizedUser == normalizedFilter ||
        normalizedUser.contains(normalizedFilter) ||
        normalizedFilter.contains(normalizedUser);
  }

  String _pickFirstNonEmpty(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final raw = data[key];
      if (raw == null) continue;
      final v = raw.toString().trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  Map<String, String> _parseInterestFields(String? rawInterest) {
    final out = <String, String>{'career': '', 'religion': '', 'ethnie': ''};
    final src = EncodingHelper.fixEncoding((rawInterest ?? '')).trim();
    if (src.isEmpty) return out;
    final parts = src.split(RegExp(r'[;\n|]+'));
    for (final part in parts) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final idx = RegExp(r'[:\-]').firstMatch(p)?.start ?? -1;
      if (idx <= 0) continue;
      final key = _norm(p.substring(0, idx));
      final val = p.substring(idx + 1).trim();
      if (val.isEmpty) continue;
      if (out['career']!.isEmpty &&
          (key.contains('carriere') ||
              key.contains('career') ||
              key.contains('profession') ||
              key.contains('centre professionnel'))) {
        out['career'] = val;
      } else if (out['religion']!.isEmpty && key.contains('religion')) {
        out['religion'] = val;
      } else if (out['ethnie']!.isEmpty &&
          (key.contains('ethnie') || key.contains('village'))) {
        out['ethnie'] = val;
      }
    }
    return out;
  }

  Map<String, String> _getUserFilterData(UserSummary user) {
    final apiData = _userFilterDataById[user.id] ?? const <String, String>{};
    final rawStructuredInterest = (apiData['interestRaw'] ?? '').trim();
    final parsed = _parseInterestFields(
      rawStructuredInterest.isNotEmpty ? rawStructuredInterest : user.interest,
    );
    final career = (apiData['career'] ?? '').trim().isNotEmpty
        ? (apiData['career'] ?? '').trim()
        : (parsed['career'] ?? '');
    final religion = (apiData['religion'] ?? '').trim().isNotEmpty
        ? (apiData['religion'] ?? '').trim()
        : (parsed['religion'] ?? '');
    final ethnie = (apiData['ethnie'] ?? '').trim().isNotEmpty
        ? (apiData['ethnie'] ?? '').trim()
        : (parsed['ethnie'] ?? '');
    final birthYear = (apiData['birthYear'] ?? '').trim();
    return {
      'career': career,
      'religion': religion,
      'ethnie': ethnie,
      'birthYear': birthYear,
      'interestRaw': rawStructuredInterest,
    };
  }

  int? _extractAge(UserSummary user) {
    final data = _getUserFilterData(user);
    final birthYearRaw = data['birthYear'] ?? '';
    final year = int.tryParse(birthYearRaw);
    if (year == null || year <= 1900) return null;
    final now = DateTime.now();
    final age = now.year - year;
    if (age < 0 || age > 120) return null;
    return age;
  }

  _AgeRangeOption? _selectedAgeRangeOption() {
    if (_selectedAgeRangeLabel == 'Toutes les tranches') return null;
    for (final opt in _ageRangeOptions) {
      if (opt.label == _selectedAgeRangeLabel) return opt;
    }
    return null;
  }

  bool _hasAdvancedFilter() {
    // Modifier pour supporter la sélection multiple
    return (_selectedCareerFilters.isNotEmpty &&
            !_selectedCareerFilters.contains('Tous')) ||
        (_selectedReligionFilters.isNotEmpty &&
            !_selectedReligionFilters.contains('Tous')) ||
        (_selectedEthnieFilters.isNotEmpty &&
            !_selectedEthnieFilters.contains('Tous')) ||
        _selectedAgeRangeLabel != 'Toutes les tranches';
  }

  void _resetAdvancedFilters() {
    setState(() {
      _selectedCareerFilters = {'Tous'};
      _selectedReligionFilters = {'Tous'};
      _selectedEthnieFilters = {'Tous'};
      _selectedAgeRangeLabel = 'Toutes les tranches';
      _showUsersWindow = true;
    });
    if (_usersSliderController.hasClients) {
      _usersSliderController.jumpToPage(_usersLoopBase);
    }
  }

  void _applyAdvancedFilters({
    required Set<String> careers,
    required Set<String> religions,
    required Set<String> ethnies,
    required String ageRange,
  }) {
    setState(() {
      _selectedCareerFilters = careers.isEmpty
          ? {'Tous'}
          : Set<String>.from(careers);
      _selectedReligionFilters = religions.isEmpty
          ? {'Tous'}
          : Set<String>.from(religions);
      _selectedEthnieFilters = ethnies.isEmpty
          ? {'Tous'}
          : Set<String>.from(ethnies);
      _selectedAgeRangeLabel = ageRange;
      _showUsersWindow = true;
    });
    if (_usersSliderController.hasClients) {
      _usersSliderController.jumpToPage(_usersLoopBase);
    }
  }

  bool _matchesInterestFilter(UserSummary user) {
    final data = _getUserFilterData(user);
    final rawInterest = EncodingHelper.fixEncoding(
      (data['interestRaw'] ?? '').isNotEmpty
          ? data['interestRaw']!
          : (user.interest ?? ''),
    );
    // Logique de filtrage avec sélection multiple (OU)
    // Si "Tous" est sélectionné, on accepte tout, sinon on vérifie si la valeur correspond à une des valeurs sélectionnées
    if (_selectedCareerFilters.isNotEmpty &&
        !_selectedCareerFilters.contains('Tous')) {
      final userCareer = data['career'] ?? '';
      final matchesCareer = _selectedCareerFilters.any(
        (f) =>
            _valueMatchesFilter(userCareer, f) ||
            _valueMatchesFilter(rawInterest, 'carriere: $f') ||
            _valueMatchesFilter(rawInterest, 'career: $f') ||
            _valueMatchesFilter(rawInterest, 'profession: $f'),
      );
      debugPrint(
        '[FILTER] career user=${user.id} value="$userCareer" raw="$rawInterest" selected=${_selectedCareerFilters.join(', ')} match=$matchesCareer',
      );
      if (!matchesCareer) return false;
    }
    if (_selectedReligionFilters.isNotEmpty &&
        !_selectedReligionFilters.contains('Tous')) {
      final userReligion = data['religion'] ?? '';
      final matchesReligion = _selectedReligionFilters.any(
        (f) =>
            _valueMatchesFilter(userReligion, f) ||
            _valueMatchesFilter(rawInterest, 'religion: $f'),
      );
      debugPrint(
        '[FILTER] religion user=${user.id} value="$userReligion" raw="$rawInterest" selected=${_selectedReligionFilters.join(', ')} match=$matchesReligion',
      );
      if (!matchesReligion) return false;
    }
    if (_selectedEthnieFilters.isNotEmpty &&
        !_selectedEthnieFilters.contains('Tous')) {
      final userEthnie = data['ethnie'] ?? '';
      final matchesEthnie = _selectedEthnieFilters.any(
        (f) =>
            _valueMatchesFilter(userEthnie, f) ||
            _valueMatchesFilter(rawInterest, 'ethnie: $f') ||
            _valueMatchesFilter(rawInterest, 'village: $f'),
      );
      debugPrint(
        '[FILTER] ethnie user=${user.id} value="$userEthnie" raw="$rawInterest" selected=${_selectedEthnieFilters.join(', ')} match=$matchesEthnie',
      );
      if (!matchesEthnie) return false;
    }
    final selectedRange = _selectedAgeRangeOption();
    if (selectedRange != null) {
      final age = _extractAge(user);
      debugPrint(
        '[FILTER] age user=${user.id} birthYear="${data['birthYear'] ?? ''}" age=$age selected=${selectedRange.label}',
      );
      // CORRECTION: Si l'âge n'est pas disponible (pas de year_of_birth),
      // on n'exclut pas l'utilisateur - il peut correspondre quel que soit le filtre d'âge
      if (age == null) {
        debugPrint(
          '[FILTER] age user=${user.id} - age non disponible, accepte par defaut',
        );
      } else if (!selectedRange.contains(age)) {
        return false;
      }
    }
    return true;
  }

  String? _extractInterestFromMap(Map<String, dynamic> data) {
    const interestKeys = [
      'interest',
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
    ];
    for (final key in interestKeys) {
      if (data.containsKey(key)) {
        final raw = data[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) return value;
        }
      }
    }
    return null;
  }

  // Extraire le texte de personnalité généré par Gemini depuis les données API
  String? _extractGeminiPersonalityFromMap(Map<String, dynamic> data) {
    const geminiKeys = [
      'gemini_personality_text',
      'personality_gemini',
      'gemini_personality',
      'ai_personality_text',
      'generated_personality',
      'personality_text',
    ];
    for (final key in geminiKeys) {
      if (data.containsKey(key)) {
        final raw = data[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) return value;
        }
      }
    }
    return null;
  }

  List<String> _buildUniqueOptions(
    Iterable<String> values, {
    String allLabel = 'Tous',
  }) {
    final byNorm = <String, String>{};
    for (final raw in values) {
      final v = raw.trim();
      if (v.isEmpty) continue;
      final key = _norm(v);
      byNorm.putIfAbsent(key, () => v);
    }
    final list = byNorm.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [allLabel, ...list];
  }

  List<String> _buildDynamicFilterOptions({
    required List<String> defaults,
    required String field,
    String allLabel = 'Tous',
  }) {
    final values = <String>[];
    values.addAll(defaults.where((e) => _norm(e) != _norm(allLabel)));

    for (final user in _users) {
      final data = _getUserFilterData(user);
      final directValue = (data[field] ?? '').trim();
      if (directValue.isNotEmpty) {
        values.add(directValue);
      }

      final parsed = _parseInterestFields(user.interest);
      final parsedValue = (parsed[field] ?? '').trim();
      if (parsedValue.isNotEmpty) {
        values.add(parsedValue);
      }
    }

    return _buildUniqueOptions(values, allLabel: allLabel);
  }

  bool _looksLikeStructuredInterest(String value) {
    final v = _norm(value);
    return v.contains('religion') ||
        v.contains('ethnie') ||
        v.contains('village') ||
        v.contains('carriere') ||
        v.contains('career') ||
        v.contains('profession') ||
        v.contains('centre professionnel');
  }

  String _extractStructuredInterestForFilters(Map<String, dynamic> data) {
    const preferredKeys = [
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
      'interest',
    ];
    for (final key in preferredKeys) {
      final raw = data[key];
      if (raw == null) continue;
      final value = EncodingHelper.fixEncoding(raw.toString()).trim();
      if (value.isEmpty) continue;
      if (_looksLikeStructuredInterest(value)) {
        return value;
      }
    }
    return '';
  }

  bool _hasSearchNoResult() {
    final query = _userSearchQuery.trim();
    if (query.isEmpty) return false;
    return _users
        .where((u) => _isOppositeGender(u.gender))
        .where(_matchesUserSearch)
        .isEmpty;
  }

  double _safeUsersPage() {
    if (!_usersSliderController.hasClients) {
      return _usersSliderController.initialPage.toDouble();
    }
    if (_usersSliderController.positions.length != 1) {
      return _usersSliderController.initialPage.toDouble();
    }
    return _usersSliderController.page ??
        _usersSliderController.initialPage.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final hasSearchNoResult = _showUserSearch && _hasSearchNoResult();
    // Modifier: réduire le footerClearance pour étendre le card jusqu'aux utilisateurs connectés
    final footerClearance = 20.0 + MediaQuery.of(context).padding.bottom;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _onPullToRefresh,
          color: AppColors.primary,
          child: CustomScrollView(
            controller: _homeScrollController,
            physics: AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(child: SizedBox.shrink()),
              // Widget des Stories
              SliverToBoxAdapter(
                child: KeyedSubtree(
                  key: _storiesRowKey,
                  child: _buildStoriesRow(),
                ),
              ),
              if (_showWelcomeCard)
                SliverToBoxAdapter(
                  child: _buildWelcomeCard(key: _welcomeCardKey),
                ),
              if (_topLovechecks.isNotEmpty)
                SliverToBoxAdapter(child: _buildTopLovechecksTitle()),
              if (_topLovechecks.isNotEmpty)
                SliverToBoxAdapter(child: _buildTopLovechecksRow()),
              if (hasSearchNoResult)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(14, 2, 14, 6),
                    child: SizedBox(
                      height: 210,
                      child: Center(
                        child: Text(
                          'Aucun résultat pour "$_userSearchQuery"',
                          style: TextStyle(fontSize: 16, color: Colors.grey),
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: _buildOnlineUsers()),
              SliverToBoxAdapter(child: _buildPendingQuestionnaireCard()),
              SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          ),
        ),
        if (_showUsersWindow)
          Positioned(
            left: 0,
            right: 0,
            top: _usersOverlayTop,
            bottom: footerClearance,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.03),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.15),
                      blurRadius: 20,
                      offset: Offset(0, -5),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  // CORRECTION: Permettre le défilement pour que la bordure ne coupe pas le dernier card
                  physics: BouncingScrollPhysics(),
                  padding: EdgeInsets.only(bottom: footerClearance + 8),
                  child: _buildAllUsers(),
                ),
              ),
            ),
          ),
        if (!_showUsersWindow)
          Positioned(
            right: 16,
            bottom: 92,
            child: SafeArea(
              child: GestureDetector(
                onTap: _showUsersWindowPanel,
                child: _buildProfilesButton(),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUserSearchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: TextField(
        controller: _userSearchController,
        onChanged: (value) {
          setState(() {
            _userSearchQuery = value;
            _dismissedSearchEmptyCard = false;
            if (value.trim().isNotEmpty) {
              _showUsersWindow = true;
            }
          });
          if (value.trim().isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_homeScrollController.hasClients) return;
              _homeScrollController.animateTo(
                0,
                duration: Duration(milliseconds: 240),
                curve: Curves.easeOut,
              );
            });
          }
        },
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Rechercher un utilisateur...',
          prefixIcon: Icon(Icons.search_rounded),
          suffixIcon: _userSearchQuery.trim().isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close_rounded),
                  onPressed: () {
                    _userSearchController.clear();
                    setState(() {
                      _userSearchQuery = '';
                      _dismissedSearchEmptyCard = false;
                    });
                  },
                ),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
    );
  }

  Widget _buildInterestFilter() {
    return Container(
      padding: EdgeInsets.fromLTRB(14, 0, 14, 0),
      child: Row(
        children: [
          // Expanded(
          //   child: Text(
          //     _selectedInterestFilter == 'Tous'
          //         ? 'Tous les centres d\'interet'
          //         : 'Centre: $_selectedInterestFilter',
          //     maxLines: 1,
          //     overflow: TextOverflow.ellipsis,
          //     style: TextStyle(
          //       fontWeight: FontWeight.w600,
          //       color: AppColors.primaryDark,
          //     ),
          //   ),
          // ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String> onChanged,
  }) {
    final byNorm = <String, String>{};
    for (final raw in items) {
      final v = raw.trim();
      if (v.isEmpty) continue;
      final key = _norm(v);
      byNorm.putIfAbsent(key, () => v);
    }
    final uniqueItems = byNorm.values.toList();
    final safeValue = uniqueItems.contains(value) ? value : uniqueItems.first;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeValue,
          isExpanded: true,
          items: uniqueItems
              .map((opt) => DropdownMenuItem(value: opt, child: Text(opt)))
              .toList(),
          onChanged: (v) {
            if (v == null) return;
            onChanged(v);
          },
        ),
      ),
    );
  }

  void showInterestFilterMenu(BuildContext context) {
    final careerOptions = _buildDynamicFilterOptions(
      defaults: _allCareerOptions,
      field: 'career',
    );
    final religionOptions = _buildDynamicFilterOptions(
      defaults: _allReligionOptions,
      field: 'religion',
    );
    final ethnieOptions = _buildDynamicFilterOptions(
      defaults: _allEthnieOptions,
      field: 'ethnie',
    );
    final ageOptions = [
      'Toutes les tranches',
      ..._ageRangeOptions.map((e) => e.label),
    ];

    // Variables pour la sélection multiple
    Set<String> tempCareerFilters = Set<String>.from(_selectedCareerFilters);
    Set<String> tempReligionFilters = Set<String>.from(
      _selectedReligionFilters,
    );
    Set<String> tempEthnieFilters = Set<String>.from(_selectedEthnieFilters);
    var tempAgeRange = _selectedAgeRangeLabel;
    var activePane = 0;
    final paneSearchQueries = List<String>.filled(4, '');
    final paneSearchControllers = List.generate(
      4,
      (_) => TextEditingController(),
    );

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final screen = MediaQuery.of(dialogContext).size;
        final dialogWidth = math.min(screen.width - 24, 620.0);
        final dialogHeight = math.min(screen.height * 0.75, 550.0);

        return StatefulBuilder(
          builder: (context, setModalState) {
            final paneTitles = [
              'Centre professionnel',
              'Religion',
              'Ethnie',
              'Tranche d\'age',
            ];
            final paneOptions = [
              careerOptions,
              religionOptions,
              ethnieOptions,
              ageOptions,
            ];
            final searchQuery = paneSearchQueries[activePane];
            final visibleOptions = paneOptions[activePane].where((opt) {
              if (searchQuery.trim().isEmpty) return true;
              if (opt == 'Tous' || opt == 'Toutes les tranches') return true;
              return _norm(opt).contains(_norm(searchQuery));
            }).toList();

            // Obtenir les filtres sélectionnés selon le panneau actif
            Set<String> getSelectedFilters(int paneIndex) {
              switch (paneIndex) {
                case 0:
                  return tempCareerFilters;
                case 1:
                  return tempReligionFilters;
                case 2:
                  return tempEthnieFilters;
                case 3:
                  return <String>{tempAgeRange};
                default:
                  return <String>{};
              }
            }

            return Dialog(
              insetPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: SizedBox(
                width: dialogWidth,
                height: dialogHeight,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Colors.grey.shade200),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Filtrer les utilisateurs',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDarker,
                              ),
                            ),
                          ),
                          // Afficher le nombre de filtres sélectionnés
                          if (activePane < 3)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _getSelectedCount(
                                  activePane,
                                  tempCareerFilters,
                                  tempReligionFilters,
                                  tempEthnieFilters,
                                ).toString(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.grey.shade50,
                                border: Border(
                                  right: BorderSide(
                                    color: Colors.grey.shade200,
                                  ),
                                ),
                              ),
                              child: ListView.builder(
                                itemCount: paneTitles.length,
                                itemBuilder: (context, index) {
                                  final selected = index == activePane;
                                  return ListTile(
                                    selected: selected,
                                    selectedTileColor: AppColors.primary
                                        .withOpacity(0.08),
                                    title: Text(
                                      paneTitles[index],
                                      style: TextStyle(
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? AppColors.primaryDarker
                                            : Colors.black87,
                                      ),
                                    ),
                                    trailing:
                                        index < 3 &&
                                            _getSelectedCount(
                                                  index,
                                                  tempCareerFilters,
                                                  tempReligionFilters,
                                                  tempEthnieFilters,
                                                ) >
                                                0
                                        ? Container(
                                            padding: EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: AppColors.primary,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Text(
                                              _getSelectedCount(
                                                index,
                                                tempCareerFilters,
                                                tempReligionFilters,
                                                tempEthnieFilters,
                                              ).toString(),
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          )
                                        : null,
                                    onTap: () =>
                                        setModalState(() => activePane = index),
                                  );
                                },
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              color: Colors.white,
                              child: Column(
                                children: [
                                  // En-tête avec "Tout sélectionner" et "Tout désélectionner"
                                  if (activePane < 3)
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade100,
                                        border: Border(
                                          bottom: BorderSide(
                                            color: Colors.grey.shade200,
                                          ),
                                        ),
                                      ),
                                      child: LayoutBuilder(
                                        builder: (context, headerConstraints) {
                                          final compact =
                                              headerConstraints.maxWidth < 170;
                                          final selectAllButton = TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              minimumSize: Size(0, 30),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () {
                                              setModalState(() {
                                                // Tout sélectionner sauf "Tous"
                                                final options =
                                                    paneOptions[activePane]
                                                        .where(
                                                          (e) => e != 'Tous',
                                                        )
                                                        .toList();
                                                if (activePane == 0) {
                                                  tempCareerFilters = options
                                                      .toSet();
                                                } else if (activePane == 1) {
                                                  tempReligionFilters = options
                                                      .toSet();
                                                } else if (activePane == 2) {
                                                  tempEthnieFilters = options
                                                      .toSet();
                                                }
                                              });
                                            },
                                            child: Text(
                                              'Tout sel.',
                                              style: TextStyle(fontSize: 11),
                                            ),
                                          );
                                          final clearButton = TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              minimumSize: Size(0, 30),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () {
                                              setModalState(() {
                                                if (activePane == 0) {
                                                  tempCareerFilters = {'Tous'};
                                                } else if (activePane == 1) {
                                                  tempReligionFilters = {
                                                    'Tous',
                                                  };
                                                } else if (activePane == 2) {
                                                  tempEthnieFilters = {'Tous'};
                                                }
                                              });
                                            },
                                            child: Text(
                                              'Aucun',
                                              style: TextStyle(fontSize: 11),
                                            ),
                                          );

                                          if (compact) {
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Cochez plusieurs options',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.grey.shade600,
                                                  ),
                                                ),
                                                SizedBox(height: 6),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.end,
                                                  children: [
                                                    selectAllButton,
                                                    clearButton,
                                                  ],
                                                ),
                                              ],
                                            );
                                          }

                                          return Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  'Cochez plusieurs options',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: Colors.grey.shade600,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              selectAllButton,
                                              clearButton,
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(12, 10, 12, 4),
                                    child: TextField(
                                      controller:
                                          paneSearchControllers[activePane],
                                      onChanged: (value) {
                                        setModalState(() {
                                          paneSearchQueries[activePane] = value;
                                        });
                                      },
                                      decoration: InputDecoration(
                                        hintText: activePane == 3
                                            ? 'Rechercher une tranche d\'age...'
                                            : 'Recherche rapide...',
                                        prefixIcon: Icon(Icons.search_rounded),
                                        suffixIcon: searchQuery.trim().isEmpty
                                            ? null
                                            : IconButton(
                                                icon: Icon(Icons.close_rounded),
                                                onPressed: () {
                                                  paneSearchControllers[activePane]
                                                      .clear();
                                                  setModalState(() {
                                                    paneSearchQueries[activePane] =
                                                        '';
                                                  });
                                                },
                                              ),
                                        isDense: true,
                                        filled: true,
                                        fillColor: Colors.grey.shade50,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          borderSide: BorderSide(
                                            color: Colors.grey.shade300,
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          borderSide: BorderSide(
                                            color: Colors.grey.shade300,
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          borderSide: BorderSide(
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: ListView.builder(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      itemCount: visibleOptions.length,
                                      itemBuilder: (context, index) {
                                        final opt = visibleOptions[index];
                                        final selectedFilters =
                                            getSelectedFilters(activePane);
                                        final isSelected = opt == 'Tous'
                                            ? selectedFilters.contains('Tous')
                                            : selectedFilters.contains(opt);

                                        return CheckboxListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                          controlAffinity:
                                              ListTileControlAffinity.leading,
                                          title: Text(opt),
                                          value: isSelected,
                                          activeColor: AppColors.primary,
                                          onChanged: (bool? value) {
                                            setModalState(() {
                                              if (activePane == 0) {
                                                if (opt == 'Tous') {
                                                  tempCareerFilters = {'Tous'};
                                                } else {
                                                  tempCareerFilters.remove(
                                                    'Tous',
                                                  );
                                                  if (value == true) {
                                                    tempCareerFilters.add(opt);
                                                  } else {
                                                    tempCareerFilters.remove(
                                                      opt,
                                                    );
                                                  }
                                                  if (tempCareerFilters
                                                      .isEmpty) {
                                                    tempCareerFilters = {
                                                      'Tous',
                                                    };
                                                  }
                                                }
                                              } else if (activePane == 1) {
                                                if (opt == 'Tous') {
                                                  tempReligionFilters = {
                                                    'Tous',
                                                  };
                                                } else {
                                                  tempReligionFilters.remove(
                                                    'Tous',
                                                  );
                                                  if (value == true) {
                                                    tempReligionFilters.add(
                                                      opt,
                                                    );
                                                  } else {
                                                    tempReligionFilters.remove(
                                                      opt,
                                                    );
                                                  }
                                                  if (tempReligionFilters
                                                      .isEmpty) {
                                                    tempReligionFilters = {
                                                      'Tous',
                                                    };
                                                  }
                                                }
                                              } else if (activePane == 2) {
                                                if (opt == 'Tous') {
                                                  tempEthnieFilters = {'Tous'};
                                                } else {
                                                  tempEthnieFilters.remove(
                                                    'Tous',
                                                  );
                                                  if (value == true) {
                                                    tempEthnieFilters.add(opt);
                                                  } else {
                                                    tempEthnieFilters.remove(
                                                      opt,
                                                    );
                                                  }
                                                  if (tempEthnieFilters
                                                      .isEmpty) {
                                                    tempEthnieFilters = {
                                                      'Tous',
                                                    };
                                                  }
                                                }
                                              } else if (activePane == 3) {
                                                tempAgeRange = opt;
                                              }
                                            });
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _resetAdvancedFilters();
                                Navigator.pop(dialogContext);
                              },
                              child: Text('Reinitialiser'),
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                _applyAdvancedFilters(
                                  careers: tempCareerFilters,
                                  religions: tempReligionFilters,
                                  ethnies: tempEthnieFilters,
                                  ageRange: tempAgeRange,
                                );
                                Navigator.pop(dialogContext);
                              },
                              child: Text('Appliquer'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Fonction helper pour obtenir le nombre de filtres sélectionnés
  int _getSelectedCount(
    int paneIndex,
    Set<String> careers,
    Set<String> religions,
    Set<String> ethnies,
  ) {
    switch (paneIndex) {
      case 0:
        return careers.contains('Tous') ? 0 : careers.length;
      case 1:
        return religions.contains('Tous') ? 0 : religions.length;
      case 2:
        return ethnies.contains('Tous') ? 0 : ethnies.length;
      default:
        return 0;
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncUsersOverlayTop();
    });
  }

  Widget _buildPendingQuestionnaireCard() {
    if (_loadingMatches) {
      return SizedBox.shrink();
    }

    final pending = _matches.where((m) => !m.completedForUser).toList();

    if (pending.isEmpty) {
      return SizedBox.shrink();
    }

    final match = pending.first;

    final partner = match.partner;

    final name = '${partner.firstName} ${partner.lastName}'.trim();

    final scheduledAt = match.scheduledForUser != null
        ? DateTime.tryParse(match.scheduledForUser!)
        : null;

    final scheduledText = scheduledAt == null
        ? null
        : 'Planifié le ${scheduledAt.day}/${scheduledAt.month}/${scheduledAt.year} à ${scheduledAt.hour.toString().padLeft(2, '0')}:${scheduledAt.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 20, vertical: 0),

      padding: EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(18),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),

            blurRadius: 12,

            offset: Offset(0, 4),
          ),
        ],

        border: Border.all(color: AppColors.bgLight.withOpacity(0.4)),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            // 'Questionnaire pour ${name.isNotEmpty ? name : 'votre partenaire'}',
            'LoveCheck avec  ${name.isNotEmpty ? name : 'votre partenaire'}',

            style: TextStyle(
              fontSize: 16,

              fontWeight: FontWeight.bold,

              color: AppColors.primaryDark,
            ),
          ),

          SizedBox(height: 6),

          Text(
            scheduledText ?? 'Répondez pour obtenir votre score.',

            style: TextStyle(color: Colors.grey[700]),
          ),

          SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    try {
                      final scheduled = await _pickSchedule();
                      if (scheduled == null) return;

                      await UserService.scheduleMatch(
                        matchId: match.id,
                        scheduledAt: scheduled,
                      );

                      await LocalNotificationService.scheduleMatchReminder(
                        matchId: match.id,
                        partnerName: name.isNotEmpty
                            ? name
                            : 'votre partenaire',
                        scheduledAt: scheduled,
                      );

                      _dismissedMatchIds.add(match.id);
                      await _loadMatches();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Questionnaire planifie.'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    } catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Erreur planification: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  },

                  child: Text('Planifier'),
                ),
              ),

              SizedBox(width: 12),

              Expanded(
                child: ElevatedButton(
                  onPressed: () async {
                    try {
                      await _openMatchForm(match.id, partner);
                    } catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Impossible d ouvrir le formulaire: $e',
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  },

                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),

                  child: Text('Repondre'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopLovechecksRow() {
    return Container(
      height: 188,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: _topLovechecks.map(_buildTopLovecheckItem).toList(),
      ),
    );
  }

  Widget _buildTopLovechecksTitle() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Row(
        children: [
          Text(
            'Top LoveCheck',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopLovecheckItem(_TopLoveUser item) {
    final user = item.user;
    final fullName = '${user.firstName} ${user.lastName}'.trim();
    final firstName = fullName.isNotEmpty
        ? fullName.split(' ')[0]
        : 'Utilisateur';
    final profileUrl = user.profileImageUrl != null
        ? _resolveAvatarUrl(user.profileImageUrl)
        : null;
    final initial = user.firstName.isNotEmpty
        ? user.firstName[0].toUpperCase()
        : 'U';
    final countLabel = item.count > 99 ? '99+' : item.count.toString();
    const cardWidth = 132.0;
    const cardHeight = 196.0;
    const rankBadgeSize = 28.0;
    const rankBadgeAnchorInset = 2.0;

    return Container(
      width: cardWidth,
      margin: EdgeInsets.only(right: 10),
      child: SizedBox(
        height: cardHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: cardWidth,
              height: cardHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  // CORRECTION: Utiliser la même couleur que le badge de numérotation
                  colors: [Colors.orange, Colors.orange.shade700],
                ),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.orange.withOpacity(0.25),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Photo de profil
                    profileUrl != null && profileUrl.isNotEmpty
                        ? Image.network(
                            profileUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            cacheWidth: (cardWidth * 3).toInt(),
                            cacheHeight: (cardHeight * 3).toInt(),
                            frameBuilder:
                                (
                                  context,
                                  child,
                                  frame,
                                  wasSynchronouslyLoaded,
                                ) {
                                  if (wasSynchronouslyLoaded || frame != null) {
                                    return child;
                                  }
                                  return _buildDefaultStoryAvatar(initial);
                                },
                            errorBuilder: (context, error, stackTrace) =>
                                _buildDefaultStoryAvatar(initial),
                          )
                        : _buildDefaultStoryAvatar(initial),
                    // Dégradé en bas pour le nom
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.82),
                            ],
                          ),
                          borderRadius: BorderRadius.vertical(
                            bottom: Radius.circular(16),
                          ),
                        ),
                      ),
                    ),
                    // Nom et badge de vérification en bas de la photo
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 8,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Badge de vérification AVANT le nom
                            if (user.isVerified)
                              Container(
                                margin: EdgeInsets.only(right: 4),
                                padding: EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Color(0xFF1877F2),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.check,
                                  size: 9,
                                  color: Colors.white,
                                ),
                              ),
                            Flexible(
                              child: Text(
                                firstName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black54,
                                      blurRadius: 2,
                                      offset: Offset(0, 1),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Badge du nombre de LoveCheck en haut à gauche:
            // 50% dedans / 50% dehors sur l'angle de la photo.
            Positioned(
              top: rankBadgeAnchorInset,
              left: rankBadgeAnchorInset,
              child: Transform.translate(
                offset: Offset(-(rankBadgeSize / 2), -(rankBadgeSize / 2)),
                child: Container(
                  width: rankBadgeSize,
                  height: rankBadgeSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.orange,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    countLabel,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeCard({Key? key}) {
    const stepTitles = [
      'Creer votre compte',
      'Repondez aux questions',
      'Invitez votre partenaire',
      'Decouvrez votre score',
    ];
    const stepDescriptions = [
      'Cliquer sur commencer le test et remplissez le formulaire.',
      'Apres avoir ete connecte repondez honnetement a une serie de questions sur vous dans l onglet profil.',
      'Envoyez une invitation a votre partenaire pour qu\'il/elle reponde egalement.',
      'Recevez une analyse detaillee de votre compatibilite.',
    ];

    final availableWidth = MediaQuery.of(context).size.width - 32;
    final stepPageHeights = <double>[
      _estimateStepCardHeight(
        title: stepTitles[0],
        description: stepDescriptions[0],
        availableWidth: availableWidth,
      ),
      _estimateStepCardHeight(
        title: stepTitles[1],
        description: stepDescriptions[1],
        availableWidth: availableWidth,
      ),
      _estimateStepCardHeight(
        title: stepTitles[2],
        description: stepDescriptions[2],
        availableWidth: availableWidth,
      ),
      _estimateStepCardHeight(
        title: stepTitles[3],
        description: stepDescriptions[3],
        availableWidth: availableWidth,
      ),
    ];
    final stepPageHeight = stepPageHeights.reduce(math.max);
    final introPageHeight = stepPageHeight;
    final infoHeights = _activeAdminInfos()
        .map(
          (info) => _estimateInfoCardHeight(
            title: info.title,
            content: info.content,
            availableWidth: availableWidth,
          ),
        )
        .toList();
    final introIndex = infoHeights.length;
    final heights = <double>[
      ...infoHeights,
      introPageHeight,
      stepPageHeight,
      stepPageHeight,
      stepPageHeight,
      stepPageHeight,
    ];
    final safeIndex = _welcomePageIndex.clamp(0, heights.length - 1);
    final pageHeight = heights.isEmpty ? introPageHeight : heights[safeIndex];
    final outerVerticalPadding = (pageHeight * 0.03).clamp(6.0, 10.0);
    final outerHorizontalPadding = (pageHeight * 0.03).clamp(8.0, 12.0);
    final outerRadius = (pageHeight * 0.09).clamp(18.0, 28.0);

    return AnimatedBuilder(
      animation: _waveAnimation,
      key: key,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _waveAnimation.value * 5),

          child: AnimatedContainer(
            duration: Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            margin: EdgeInsets.zero,

            padding: EdgeInsets.symmetric(vertical: 4),

            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(outerRadius),
            ),

            child: Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(
                  height: pageHeight,
                  child: PageView(
                    controller: _welcomePageController,
                    physics: BouncingScrollPhysics(),
                    onPageChanged: (index) {
                      if (!mounted) return;
                      setState(() => _welcomePageIndex = index);
                    },
                    children: [
                      ..._activeAdminInfos().map(_buildAdminInfoPage),
                      _buildWelcomeIntroPage(),
                      _buildStepCard(
                        stepNumber: 1,
                        title: 'Creer votre compte',
                        description:
                            'Cliquer sur commencer le test et remplissez le formulaire.',
                        icon: Icons.login_sharp,
                        color: Color.fromARGB(255, 4, 73, 4),
                        cardHeight: stepPageHeight,
                      ),
                      _buildStepCard(
                        stepNumber: 2,
                        title: 'Repondez aux questions',
                        description:
                            'Apres avoir ete connecte repondez honnetement a une serie de questions sur vous dans l onglet profil.',
                        icon: Icons.question_answer,
                        color: AppColors.primary,
                        cardHeight: stepPageHeight,
                      ),
                      _buildStepCard(
                        stepNumber: 3,
                        title: 'Invitez votre partenaire',
                        description:
                            'Envoyez une invitation a votre partenaire pour qu\'il/elle reponde egalement.',
                        icon: Icons.person_add,
                        color: Color.fromARGB(255, 243, 120, 64),
                        cardHeight: stepPageHeight,
                      ),
                      _buildStepCard(
                        stepNumber: 4,
                        title: 'Decouvrez votre score',
                        description:
                            'Recevez une analyse detaillee de votre compatibilite.',
                        icon: Icons.insights,
                        color: Color.fromARGB(255, 252, 61, 61),
                        cardHeight: stepPageHeight,
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 2,
                  right: -6,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _hideWelcomeCard,
                      borderRadius: BorderRadius.circular(24),
                      child: Ink(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.white, Color(0xFFFFE5F2)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.primary.withOpacity(0.25),
                            width: 1.2,
                          ),
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: AppColors.primaryDark,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStepCard({
    required int stepNumber,

    required String title,

    required String description,

    required IconData icon,

    required Color color,
    required double cardHeight,
  }) {
    return SizedBox(
      width: double.infinity,
      height: cardHeight,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: 6),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.1),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
          border: Border.all(color: color.withOpacity(0.2), width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(0.4),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  stepNumber.toString(),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 24),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: color,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[700],
                height: 1.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeIntroPage() {
    return SingleChildScrollView(
      physics: NeverScrollableScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Image.asset(
                'assets/icon/logo_white.png',
                width: 28,
                height: 28,
                fit: BoxFit.contain,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: 10),
            Text(
              'Bienvenue sur YouLuve',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Decouvrez votre compatibilite amoureuse et renforcez votre relation avec des analyses personnalisees.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.black87,
                height: 1.35,
              ),
            ),
            SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminInfoPage(AdminInfo info) {
    return SingleChildScrollView(
      physics: NeverScrollableScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.campaign_rounded,
                color: AppColors.primary,
                size: 28,
              ),
            ),
            SizedBox(height: 10),
            Text(
              info.title.isNotEmpty ? info.title : 'Information',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            SizedBox(height: 8),
            Text(
              info.content,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.black87,
                height: 1.35,
              ),
            ),
            SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  double _estimateWelcomeIntroHeight({required double availableWidth}) {
    final textWidth = (availableWidth - 24).clamp(180.0, 420.0);
    final titlePainter = TextPainter(
      text: TextSpan(
        text: 'Bienvenue sur YouLuve',
        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: textWidth);

    final descriptionPainter = TextPainter(
      text: TextSpan(
        text:
            'Decouvrez votre compatibilite amoureuse et renforcez votre relation avec des analyses personnalisees.',
        style: TextStyle(fontSize: 16, height: 1.35),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: textWidth);

    final contentHeight =
        12 + // top padding
        52 + // logo area
        10 +
        titlePainter.height +
        8 +
        descriptionPainter.height +
        8 +
        24 + // indicator row
        10; // bottom padding
    return contentHeight.clamp(195.0, 300.0);
  }

  double _estimateInfoCardHeight({
    required String title,
    required String content,
    required double availableWidth,
  }) {
    final textWidth = (availableWidth - 24).clamp(180.0, 420.0);
    final titlePainter = TextPainter(
      text: TextSpan(
        text: title.isNotEmpty ? title : 'Information',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: textWidth);

    final contentPainter = TextPainter(
      text: TextSpan(
        text: content,
        style: TextStyle(fontSize: 16, height: 1.35),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: textWidth);

    final contentHeight =
        12 + // top padding
        52 + // icon area
        10 +
        titlePainter.height +
        8 +
        contentPainter.height +
        8 +
        24 + // indicator row
        10; // bottom padding
    return contentHeight.clamp(195.0, 320.0);
  }

  double _estimateStepCardHeight({
    required String title,
    required String description,
    required double availableWidth,
  }) {
    final textWidth = availableWidth.clamp(180.0, 420.0);
    final titlePainter = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: textWidth);

    final descriptionPainter = TextPainter(
      text: TextSpan(
        text: description,
        style: TextStyle(fontSize: 16, height: 1.3),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: textWidth);

    final contentHeight =
        32 + // top+bottom padding
        52 + // number bubble
        12 +
        math.max(24.0, titlePainter.height) +
        10 +
        descriptionPainter.height;

    return contentHeight.clamp(230.0, 340.0);
  }

  Widget _buildOnlineUsers() {
    final visibleUsers = _onlineFriends;

    if (visibleUsers.isEmpty) {
      return SizedBox.shrink();
    }

    const int usersPerRow = 4;
    const int rowsPerPage = 10;
    const int usersPerPage = usersPerRow * rowsPerPage;
    final totalPages = (visibleUsers.length / usersPerPage).ceil();
    final gridHeight = (MediaQuery.of(context).size.height * 0.62).clamp(
      340.0,
      700.0,
    );

    final usersGrid = Container(
      margin: EdgeInsets.fromLTRB(14, 0, 14, 2),
      height: gridHeight,
      child: PageView.builder(
        itemCount: totalPages,
        scrollDirection: Axis.horizontal,
        physics: BouncingScrollPhysics(),
        itemBuilder: (context, pageIndex) {
          final start = pageIndex * usersPerPage;
          final end = math.min(start + usersPerPage, visibleUsers.length);
          final pageUsers = visibleUsers.sublist(start, end);

          return GridView.builder(
            padding: EdgeInsets.zero,
            physics: BouncingScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: usersPerRow,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: pageUsers.length,
            itemBuilder: (context, index) {
              return _buildOnlineUserItem(pageUsers[index]);
            },
          );
        },
      ),
    );

    return IgnorePointer(
      ignoring: _showUsersWindow,
      child: AnimatedOpacity(
        duration: Duration(milliseconds: 220),
        opacity: _showUsersWindow ? 0.65 : 1,
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(
            sigmaX: _showUsersWindow ? 1.8 : 0,
            sigmaY: _showUsersWindow ? 1.8 : 0,
          ),
          child: usersGrid,
        ),
      ),
    );
  }

  Widget _buildOnlineFriendsLabel() {
    final count = _onlineFriends.where((f) => f.isOnline).length;

    if (_loadingOnline || _onlineFriends.isEmpty) {
      return SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 6, 14, 8),
      child: Row(
        children: [
          // Container(
          //   width: 8,
          //   height: 8,
          //   decoration: BoxDecoration(
          //     color: Colors.green,
          //     shape: BoxShape.circle,
          //   ),
          // ),
          // SizedBox(width: 8),
          // Text(
          //   'Utilisateurs connectes ($count) puis non connectes',
          //   style: TextStyle(
          //     fontSize: 13,
          //     fontWeight: FontWeight.w700,
          //     color: Color(0xFF4A148C),
          //   ),
          // ),
        ],
      ),
    );
  }

  Widget _buildOnlineUserItem(Friend user) {
    final name = '${user.firstName} ${user.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    final url = _resolveAvatarUrl(user.profileImageUrl);

    return GestureDetector(
      onTap: () {
        // Rechercher l'utilisateur complet dans la liste _users pour obtenir le texte Gemini
        final fullUser = _users.where((u) => u.id == user.id).firstOrNull;
        final userToShow =
            fullUser ??
            UserSummary(
              id: user.id,
              email: user.email,
              firstName: user.firstName,
              lastName: user.lastName,
              gender: user.gender,
              profileImageUrl: user.profileImageUrl,
              coverImageUrl: user.coverImageUrl,
            );
        Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) {
              return FadeTransition(
                opacity: animation,
                child: PublicProfileScreen(user: userToShow, hasMatch: false),
              );
            },
            transitionDuration: Duration(milliseconds: 500),
          ),
        );
      },

      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final avatarSize = math.min(60.0, constraints.maxHeight * 0.76);
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  children: [
                    AnimatedContainer(
                      duration: Duration(milliseconds: 300),
                      width: avatarSize,
                      height: avatarSize,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [AppColors.primary, AppColors.primaryDark],
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withOpacity(0.25),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: url != null
                            ? Image.network(
                                url,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Center(
                                      child: Text(
                                        initial,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                              )
                            : Center(
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    if (user.isOnline)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.4),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 4),
                Flexible(
                  child: Text(
                    name.isNotEmpty ? name.split(' ')[0] : 'Utilisateur',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4A148C),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildInvitationsSection(
    String title,
    List<Invitation> invitations,
    bool isReceived,
  ) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 20, vertical: 10),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          ...invitations.map((invitation) {
            return _buildInvitationCard(invitation, isReceived);
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildInvitationCard(Invitation invitation, bool isReceived) {
    final invitedUser = isReceived ? invitation.fromUser : invitation.toUser;
    // Rechercher l'utilisateur complet dans la liste _users pour obtenir le texte Gemini
    final fullUser = _users.where((u) => u.id == invitedUser.id).firstOrNull;
    final user = fullUser ?? invitedUser;

    final name = '${user.firstName} ${user.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final status = invitation.status;

    return AnimatedContainer(
      duration: Duration(milliseconds: 300),

      margin: EdgeInsets.only(bottom: 12),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),

            blurRadius: 15,

            offset: Offset(0, 5),
          ),
        ],

        border: Border.all(color: AppColors.bgLight.withOpacity(0.3)),
      ),

      child: ListTile(
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        horizontalTitleGap: 14,
        minLeadingWidth: 56,

        leading: _buildUserAvatar(user),

        title: Text(
          name.isNotEmpty ? name : 'Utilisateur',

          style: TextStyle(
            fontWeight: FontWeight.bold,

            fontSize: 16,

            color: Color(0xFF4A148C),
          ),
        ),

        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [SizedBox(height: 8), _buildStatusChip(status)],
        ),

        trailing: isReceived && status == 'pending'
            ? SizedBox(
                width: 86,

                child: FittedBox(
                  fit: BoxFit.scaleDown,

                  alignment: Alignment.centerRight,

                  child: Row(
                    mainAxisSize: MainAxisSize.min,

                    children: [
                      _buildActionButton(
                        icon: Icons.check_circle_rounded,

                        color: Colors.green,

                        onPressed: () =>
                            _respondInvitation(invitation, 'accepted'),

                        tooltip: 'Accepter',
                      ),

                      SizedBox(width: 6),

                      _buildActionButton(
                        icon: Icons.cancel_rounded,

                        color: Colors.red,

                        onPressed: () =>
                            _respondInvitation(invitation, 'rejected'),

                        tooltip: 'Refuser',
                      ),
                    ],
                  ),
                ),
              )
            : (!isReceived && status == 'pending')
            ? SizedBox(
                width: 60,

                child: FittedBox(
                  fit: BoxFit.scaleDown,

                  alignment: Alignment.centerRight,

                  child: _buildActionButton(
                    icon: Icons.close_rounded,

                    color: Colors.red,

                    onPressed: () => _cancelInvitation(invitation),

                    tooltip: 'Annuler',
                  ),
                ),
              )
            : null,

        onTap: () {
          Navigator.push(
            context,

            PageRouteBuilder(
              pageBuilder: (context, animation, secondaryAnimation) {
                return FadeTransition(
                  opacity: animation,

                  child: PublicProfileScreen(
                    user: user,
                    hasMatch: _matches.any((m) => m.partner.id == user.id),
                  ),
                );
              },

              transitionDuration: Duration(milliseconds: 500),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAllUsers() {
    final baseUsers = _users.where((u) => _isOppositeGender(u.gender)).toList();

    // CORRECTION: Exclure les utilisateurs déjà matchés ET ceux avec une invitation envoyée
    final matchedUserIds = _matches.map((m) => m.partner.id).toSet();
    // Ajouter les utilisateurs auxquels on a déjà envoyé une invitation
    final invitedUserIds = _sentInvitations
        .where((i) => i.status.toLowerCase() == 'pending')
        .map((i) => i.toUser.id)
        .toSet();
    // Combiner les IDs à exclure
    final excludedUserIds = {...matchedUserIds, ...invitedUserIds};
    final nonMatchedUsers = baseUsers
        .where((u) => !excludedUserIds.contains(u.id))
        .toList();

    final interestFiltered = nonMatchedUsers
        .where(_matchesInterestFilter)
        .toList();
    final filteredUsers = interestFiltered.where(_matchesUserSearch).toList();
    debugPrint(
      '[FILTER] summary currentGender=$_currentUserGender totalUsers=${_users.length} baseUsers=${baseUsers.length} excluded=${excludedUserIds.length} nonMatched=${nonMatchedUsers.length} interestFiltered=${interestFiltered.length} searchFiltered=${filteredUsers.length} career=${_selectedCareerFilters.join(',')} religion=${_selectedReligionFilters.join(',')} ethnie=${_selectedEthnieFilters.join(',')} age=$_selectedAgeRangeLabel',
    );
    final showSearchNoResultCard =
        _userSearchQuery.trim().isNotEmpty &&
        filteredUsers.isEmpty &&
        !_dismissedSearchEmptyCard;
    final hideDismissedSearchCard =
        _userSearchQuery.trim().isNotEmpty &&
        filteredUsers.isEmpty &&
        _dismissedSearchEmptyCard;
    final showInterestNoResultCard =
        _userSearchQuery.trim().isEmpty &&
        _hasAdvancedFilter() &&
        filteredUsers.isEmpty;

    // Trier les utilisateurs par date de création (plus récent en premier)
    final visibleUsers = List<UserSummary>.from(filteredUsers);
    visibleUsers.sort((a, b) {
      // Si les deux ont une date de création, trier par date décroissante
      if (a.createdAt != null &&
          a.createdAt!.isNotEmpty &&
          b.createdAt != null &&
          b.createdAt!.isNotEmpty) {
        try {
          final dateA = DateTime.parse(a.createdAt!);
          final dateB = DateTime.parse(b.createdAt!);
          return dateB.compareTo(dateA); // Plus récent en premier
        } catch (e) {
          // Si le parsing échoue, fallback sur l'ID
        }
      }
      // Fallback: trier par ID décroissant (suppose que les IDs plus élevés sont plus récents)
      return b.id.compareTo(a.id);
    });

    return Container(
      // margin: EdgeInsets.fromLTRB(14, 0, 14, 8),
      // Modifier: réduire la marge pour étendre le card vers le bas
      margin: EdgeInsets.fromLTRB(14, 0, 14, 50),
      // CORRECTION: Ajouter un padding en haut pour que le conteneur ne coupe pas le dernier card
      padding: EdgeInsets.only(top: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // CORRECTION: Les cartes utilisateur occupent tout l'écran sans limitation
          double availableHeight = constraints.maxHeight;
          final screenHeight = MediaQuery.of(context).size.height;
          final screenWidth = MediaQuery.of(context).size.width;

          // Calculer la hauteur disponible en pourcentage de l'écran
          final bottomNavHeight = 80.0 + MediaQuery.of(context).padding.bottom;
          final appBarHeight = 80.0;
          final topPadding = MediaQuery.of(context).padding.top;
          final availableScreenHeight =
              screenHeight - appBarHeight - bottomNavHeight - topPadding - 30;

          // Utiliser tout l'espace disponible pour les cartes (sans limitation)
          final fullScreenHeight = availableScreenHeight;

          // Vérification plus robuste pour les dimensions invalides
          if (!availableHeight.isFinite ||
              availableHeight < availableScreenHeight * 0.5 ||
              availableHeight.isNaN ||
              availableHeight > screenHeight) {
            availableHeight = fullScreenHeight;
          }

          // Hauteur basée sur l'écran - occupe tout l'écran sans limitation
          // const double headerSectionHeight = 44;
          const double headerSectionHeight = 20;
          // Augmenter la hauteur de la fenêtre utilisateurs pour afficher
          // confortablement la photo, le bouton et le texte d'astuce.
          double usersCardHeight = availableScreenHeight * 0.96;
          // Pas de limite maximale - utiliser tout l'espace disponible
          final minHeight = availableScreenHeight * 0.90;
          if (usersCardHeight < minHeight) {
            usersCardHeight = minHeight;
          }

          // CORRECTION SUPPLÉ‰MENTAIRE: Forcer un rebuild complet si nécessaire
          // en utilisant une clé unique basée sur les dimensions et un timestamp
          return AnimatedContainer(
            duration: Duration(milliseconds: 100),
            key: ValueKey(
              'users_card_${availableHeight.toInt()}_${constraints.maxWidth.toInt()}',
            ),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    SizedBox(
                      height: headerSectionHeight,
                      child: _buildInterestFilter(),
                    ),
                    if (visibleUsers.isEmpty && _loadingUsers)
                      SizedBox(
                        height: usersCardHeight,
                        child: _buildUsersSkeleton(),
                      )
                    else if (showSearchNoResultCard)
                      SizedBox(
                        height: usersCardHeight,
                        child: _buildSearchEmptyState(),
                      )
                    else if (showInterestNoResultCard)
                      SizedBox(
                        height: usersCardHeight,
                        child: _buildAdvancedFilterEmptyState(),
                      )
                    else if (hideDismissedSearchCard)
                      SizedBox(height: usersCardHeight)
                    else if (visibleUsers.isEmpty)
                      SizedBox(
                        height: usersCardHeight,
                        child: Center(child: _buildEmptyState()),
                      )
                    else
                      SizedBox(
                        // Laisser plus d'espace vertical au contenu du card principal.
                        height: usersCardHeight + 100,
                        child: Column(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onLongPress: _hideUsersWindow,
                                child: Container(
                                  height: usersCardHeight,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    // vertical: 14,
                                    vertical: 0,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(24),
                                    // CORRECTION: Retirer la bordure pour permettre aux cartes de s'afficher correctement
                                    // border: Border.all(
                                    //   color: Colors.white.withOpacity(0.25),
                                    //   width: 0.6,
                                    // ),
                                    // CORRECTION: Augmenter l'élévation pour rendre le conteneur plus "soulevé"
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.primary.withOpacity(
                                          0.15,
                                        ),
                                        blurRadius: 24,
                                        offset: Offset(0, 12),
                                        spreadRadius: 2,
                                      ),
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.08),
                                        blurRadius: 18,
                                        offset: Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: PageView.builder(
                                    controller: _usersSliderController,
                                    physics: BouncingScrollPhysics(),
                                    itemBuilder: (context, index) {
                                      if (visibleUsers.isEmpty) {
                                        return _buildEmptyState();
                                      }
                                      final realIndex =
                                          index % visibleUsers.length;
                                      return AnimatedBuilder(
                                        animation: _usersSliderController,
                                        builder: (context, child) {
                                          final page = _safeUsersPage();
                                          final delta = (page - index)
                                              .abs()
                                              .clamp(0.0, 1.0);
                                          final scale = 1.0 - (delta * 0.06);
                                          final translateX = -delta * 40;
                                          final translateY = delta * 18;
                                          return Transform.translate(
                                            offset: Offset(
                                              translateX,
                                              translateY,
                                            ),
                                            child: Transform.scale(
                                              scale: scale,
                                              child: Opacity(
                                                opacity: 1.0 - (delta * 0.25),
                                                child: child,
                                              ),
                                            ),
                                          );
                                        },
                                        child: Padding(
                                          padding: EdgeInsets.only(top: 0),
                                          // padding: EdgeInsets.only(top: 14),
                                          child: _buildUserStairItem(
                                            visibleUsers[realIndex],
                                            visibleUsers[(realIndex + 1) %
                                                visibleUsers.length],
                                            visibleUsers[(realIndex + 2) %
                                                visibleUsers.length],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchEmptyState() {
    final query = _userSearchQuery.trim();
    return SizedBox(
      height: double.infinity,
      width: double.infinity,
      child: Align(
        alignment: Alignment(0, -0.28),
        child: AnimatedBuilder(
          animation: _waveAnimation,
          builder: (context, _) {
            final pulse = 1.0 + (_waveAnimation.value.abs() * 0.08);
            final floatY = _waveAnimation.value * 10;
            return Transform.translate(
              offset: Offset(0, floatY),
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 20),
                padding: EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.primary.withOpacity(0.2),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.14),
                      blurRadius: 16,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: -14,
                      left: -8,
                      child: Transform.rotate(
                        angle: _waveAnimation.value * 0.25,
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          // color: const Color.fromARGB(255, 247, 100, 2),
                          color: Colors.amber.shade600,
                          size: 20,
                        ),
                      ),
                    ),
                    Positioned(
                      top: -10,
                      right: -6,
                      child: Transform.rotate(
                        angle: -_waveAnimation.value * 0.25,
                        child: Icon(
                          Icons.celebration_rounded,
                          color: AppColors.primary.withOpacity(0.8),
                          size: 20,
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: pulse,
                          child: Icon(
                            Icons.search_off_rounded,
                            size: 58,
                            color: AppColors.primary.withOpacity(0.45),
                          ),
                        ),
                        SizedBox(height: 14),
                        Text(
                          'Aucun résultat trouvé',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDarker,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Aucun résultat pour "$query"',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[700],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Essayez avec un autre nom ou vérifiez l\'orthographe.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[600],
                          ),
                        ),
                        SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () {
                                if (!mounted) return;
                                setState(() {
                                  _dismissedSearchEmptyCard = true;
                                });
                              },
                              icon: Icon(Icons.close_rounded),
                              label: Text('Fermer'),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                if (!mounted) return;
                                _userSearchController.clear();
                                setState(() {
                                  _userSearchQuery = '';
                                  _dismissedSearchEmptyCard = false;
                                });
                              },
                              icon: Icon(Icons.backspace_outlined),
                              label: Text('Effacer'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildUsersSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Column(
        children: List.generate(3, (index) {
          return Container(
            margin: EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withOpacity(0.18)),
            ),
            child: Padding(
              padding: EdgeInsets.all(10),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        SizedBox(height: 6),
                        Container(
                          width: 140,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildAdvancedFilterEmptyState() {
    final details = <String>[];
    // Modifier pour supporter la sélection multiple
    if (_selectedCareerFilters.isNotEmpty &&
        !_selectedCareerFilters.contains('Tous')) {
      final careers = _selectedCareerFilters.join(', ');
      details.add('Centre pro: $careers');
    }
    if (_selectedReligionFilters.isNotEmpty &&
        !_selectedReligionFilters.contains('Tous')) {
      final religions = _selectedReligionFilters.join(', ');
      details.add('Religion: $religions');
    }
    if (_selectedEthnieFilters.isNotEmpty &&
        !_selectedEthnieFilters.contains('Tous')) {
      final ethnies = _selectedEthnieFilters.join(', ');
      details.add('Ethnie: $ethnies');
    }
    if (_selectedAgeRangeLabel != 'Toutes les tranches') {
      details.add('Age: $_selectedAgeRangeLabel');
    }
    final subtitle = details.isEmpty
        ? 'Aucun utilisateur ne correspond au filtre sélectionné.'
        : details.join(' | ');
    return SizedBox(
      height: double.infinity,
      width: double.infinity,
      child: Align(
        alignment: Alignment(0, -0.18),
        child: Container(
          margin: EdgeInsets.symmetric(horizontal: 20),
          padding: EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: AppColors.primary.withOpacity(0.2),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withOpacity(0.12),
                blurRadius: 14,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.filter_alt_off_rounded,
                size: 56,
                color: AppColors.primary.withOpacity(0.45),
              ),
              SizedBox(height: 14),
              Text(
                'Aucun utilisateur ne correspond aux critères',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDarker,
                ),
              ),
              SizedBox(height: 8),
              Text(
                subtitle.isNotEmpty
                    ? 'Essayez avec d\'autres filtres'
                    : 'Aucun utilisateur ne correspond aux filtres sélectionnés',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey[700]),
              ),
              SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _resetAdvancedFilters,
                    icon: Icon(Icons.refresh_rounded, size: 18),
                    label: Text('Réinitialiser'),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _hideUsersWindow,
                    icon: Icon(Icons.close_rounded, size: 18),
                    label: Text('Fermer'),
                    style: ElevatedButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _hideUsersWindow() {
    if (!_showUsersWindow) return;
    if (!mounted) return;
    setState(() => _showUsersWindow = false);
    _cardInfoController.reset();
  }

  void _hideWelcomeCard() {
    if (!_showWelcomeCard) return;
    if (!mounted) return;
    setState(() => _showWelcomeCard = false);
    _persistWelcomeCardState(isHidden: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncUsersOverlayTop();
    });
  }

  void _showWelcomeCardPanel() {
    if (_showWelcomeCard) return;
    if (!mounted) return;
    setState(() => _showWelcomeCard = true);
    _persistWelcomeCardState(isHidden: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncUsersOverlayTop();
    });
  }

  Future<void> _restoreWelcomeCardState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hidden = prefs.getBool(_welcomeHiddenKey) ?? false;
      if (!mounted) return;
      setState(() {
        _showWelcomeCard = !hidden;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncUsersOverlayTop();
      });
    } catch (_) {}
  }

  Future<void> _persistWelcomeCardState({required bool isHidden}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_welcomeHiddenKey, isHidden);
    } catch (_) {}
  }

  Widget _buildShowWelcomeButton() {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: _showWelcomeCardPanel,
          style: TextButton.styleFrom(foregroundColor: AppColors.primaryDark),
          icon: Icon(Icons.unfold_more_rounded),
          label: Text('Reouvrir bienvenue'),
        ),
      ),
    );
  }

  void _showUsersWindowPanel() {
    if (_showUsersWindow) return;
    if (!mounted) return;

    // Montrer immédiatement le panel utilisateur
    setState(() {
      _showUsersWindow = true;
      _hasScrolledBackground = false; // Reset scroll state when showing users
      if (!_loadingUsers && _users.isEmpty) {
        _loadingUsers = true;
      }
    });

    // Handle card info animation - set value immediately to ensure visibility
    _cardInfoController.value = 1.0;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncUsersOverlayTop();

      // Précharger les avatars pour un rendu direct
      for (final user in _users.take(12)) {
        final url = _resolveAvatarUrl(user.profileImageUrl);
        if (url != null && url.isNotEmpty) {
          precacheImage(NetworkImage(url), context);
        }
      }
    });

    // Charger ou rafraichir les utilisateurs en arrière-plan
    if (_users.isEmpty) {
      _loadUsers();
    }
  }

  // Méthode pour construire la rangée des stories
  Widget _buildStoriesRow() {
    if (_loadingStories) {
      return Container(
        height: 120,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: List.generate(4, (index) {
            return Container(
              margin: EdgeInsets.only(right: 10),
              width: 70,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(18),
              ),
            );
          }),
        ),
      );
    }

    // Afficher un message si aucune story n'est disponible
    if (_storyGroups.isEmpty) {
      return Container(
        height: 120,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [_buildAddStoryItem()],
        ),
      );
    }

    return Container(
      height: 120,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          // Story de l'utilisateur actuel (pour ajouter une story)
          _buildAddStoryItem(),
          // Stories des autres utilisateurs
          ..._storyGroups.map((group) => _buildStoryItem(group)),
        ],
      ),
    );
  }

  // Widget pour le cercle "+" de l'utilisateur actuel
  Widget _buildAddStoryItem() {
    final profileUrl = _currentUserProfileImageUrlForStory;
    final firstName = _currentUserFirstNameForStory ?? 'Vous';
    final initial = firstName.isNotEmpty ? firstName[0].toUpperCase() : 'V';

    return GestureDetector(
      onTap: _showAddStoryDialog,
      child: Container(
        width: 86,
        margin: EdgeInsets.only(right: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Avatar avec le bouton +
            SizedBox(
              height: 72,
              width: 72,
              child: Stack(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryDark],
                      ),
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.3),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: profileUrl != null && profileUrl.isNotEmpty
                          ? Image.network(
                              profileUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 112,
                              cacheHeight: 112,
                              errorBuilder: (context, error, stackTrace) =>
                                  _buildDefaultStoryAvatar(initial),
                            )
                          : _buildDefaultStoryAvatar(initial),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Icon(Icons.add, color: Colors.white, size: 12),
                    ),
                  ),
                ],
              ),
            ),
            // Texte "Votre story" avec hauteur fixe
            SizedBox(
              height: 14,
              child: Text(
                'Votre story',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Avatar par défaut pour les stories
  Widget _buildDefaultStoryAvatar(String initial) {
    return Container(
      color: Colors.orange,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  // Widget pour afficher une story d'un autre utilisateur
  Widget _buildStoryItem(StoryGroup group) {
    final user = group.user;
    final name = '${user.firstName} ${user.lastName}'.trim();
    final firstName = name.isNotEmpty ? name.split(' ')[0] : 'Utilisateur';
    final profileUrl = user.profileImageUrl != null
        ? _resolveAvatarUrl(user.profileImageUrl)
        : null;
    final initial = user.firstName.isNotEmpty
        ? user.firstName[0].toUpperCase()
        : 'U';
    final hasUnviewed = group.hasUnviewedStories;
    final firstStory = group.stories.isNotEmpty ? group.stories.first : null;

    return GestureDetector(
      onTap: () => _showStoryViewer(group),
      child: Container(
        width: 86,
        margin: EdgeInsets.only(right: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                // Cercle extérieur (gradient si non vu)
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: hasUnviewed
                        ? LinearGradient(
                            colors: [
                              Color(0xFFFF6B6B),
                              Color.fromARGB(255, 243, 141, 9),
                              // Color(0xFFFF6B6B),
                              // Color(0xFFFFE66D),
                              AppColors.primary,
                            ],
                          )
                        : null,
                    border: !hasUnviewed
                        ? Border.all(color: Colors.grey.shade300, width: 1)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: hasUnviewed
                            ? AppColors.primary.withOpacity(0.3)
                            : Colors.grey.withOpacity(0.2),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  padding: hasUnviewed ? EdgeInsets.all(2) : EdgeInsets.zero,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: ClipOval(
                      child: profileUrl != null
                          ? Image.network(
                              profileUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 112,
                              cacheHeight: 112,
                              errorBuilder: (context, error, stackTrace) =>
                                  _buildDefaultStoryAvatar(initial),
                            )
                          : _buildDefaultStoryAvatar(initial),
                    ),
                  ),
                ),
                // Afficher une miniature de la story si disponible
                if (firstStory != null && firstStory.mediaType == 'video')
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1),
                      ),
                      child: Icon(
                        Icons.play_arrow,
                        color: Colors.white,
                        size: 12,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 4),
            SizedBox(
              height: 14,
              child: Text(
                firstName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: hasUnviewed ? FontWeight.bold : FontWeight.w600,
                  color: hasUnviewed ? AppColors.primaryDark : Colors.grey[700],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Afficher la boîte de dialogue pour ajouter une story
  Future<void> _showAddStoryDialog() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ajouter une Story',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            SizedBox(height: 20),
            ListTile(
              leading: Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.photo_library, color: AppColors.primary),
              ),
              title: Text('Photo depuis la galerie'),
              onTap: () => Navigator.pop(context, 'gallery_image'),
            ),
            ListTile(
              leading: Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.video_library, color: AppColors.primary),
              ),
              title: Text('Vidéo depuis la galerie'),
              onTap: () => Navigator.pop(context, 'gallery_video'),
            ),
            ListTile(
              leading: Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.videocam, color: AppColors.primary),
              ),
              title: Text('Enregistrer une vidéo'),
              onTap: () => Navigator.pop(context, 'camera_video'),
            ),
            SizedBox(height: 10),
          ],
        ),
      ),
    );

    if (source == null || !mounted) return;

    // Ajouter un indicateur de chargement
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Container(
          padding: EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
      ),
    );

    try {
      final ImagePicker _picker = ImagePicker();

      if (source == 'gallery_image') {
        // Sélectionner une image depuis la galerie
        final XFile? image = await _picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 80,
        );

        if (image != null && mounted) {
          // Fermer le dialogue de chargement
          Navigator.pop(context);

          // Naviguer vers l'écran de création de story
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  CreateStoryScreen(imagePath: image.path, isVideo: false),
            ),
          ).then((_) {
            // Recharger les stories après la création
            _loadStories();
          });
          return;
        }
      } else if (source == 'gallery_video') {
        // Sélectionner une vidéo depuis la galerie
        final XFile? video = await _picker.pickVideo(
          source: ImageSource.gallery,
          maxDuration: Duration(seconds: 30),
        );

        if (video != null && mounted) {
          // Fermer le dialogue de chargement
          Navigator.pop(context);

          // Naviguer vers l'écran de création de story
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  CreateStoryScreen(imagePath: video.path, isVideo: true),
            ),
          ).then((_) {
            // Recharger les stories après la création
            _loadStories();
          });
          return;
        }
      } else if (source == 'camera_video') {
        // Enregistrer une vidéo
        final XFile? video = await _picker.pickVideo(
          source: ImageSource.camera,
          maxDuration: Duration(seconds: 30),
        );

        if (video != null && mounted) {
          // Fermer le dialogue de chargement
          Navigator.pop(context);

          // Naviguer vers l'écran de création de story
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  CreateStoryScreen(imagePath: video.path, isVideo: true),
            ),
          ).then((_) {
            // Recharger les stories après la création
            _loadStories();
          });
          return;
        }
      }
    } catch (e) {
      debugPrint('Erreur lors de la sélection: $e');
    }

    // Fermer le dialogue de chargement en cas d'erreur ou d'annulation
    if (mounted) {
      Navigator.pop(context); // Fermer le dialogue de chargement
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sélection annulée ou erreur'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  // Afficher le viewer de story
  void _showStoryViewer(StoryGroup group) {
    if (group.stories.isEmpty) return;

    // Marquer la story comme vue
    final firstStory = group.stories.first;
    UserService.viewStory(firstStory.id).catchError((_) {});

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _StoryViewerSheet(
        storyGroup: group,
        onViewed: () {
          // Recharger les stories pour mettre É  jour l'état vu
          _loadStories();
        },
      ),
    );
  }

  void _syncUsersOverlayTop() {
    if (!mounted) return;
    final safeTop = MediaQuery.of(context).padding.top;
    // Modifier: commencer plus haut pour atteindre les stories
    double targetTop = 80;

    final storiesCtx = _storiesRowKey.currentContext;
    final storiesBox = storiesCtx?.findRenderObject();
    if (storiesBox is RenderBox) {
      final storiesDy = storiesBox.localToGlobal(Offset.zero).dy;
      final storiesBottom = storiesDy - safeTop + storiesBox.size.height;
      // Modifier: utiliser une valeur plus petite pour aller jusqu'aux stories
      targetTop = (storiesBottom - 20).clamp(50.0, 180.0);
    }

    if ((targetTop - _usersOverlayTop).abs() < 1) return;
    setState(() {
      _usersOverlayTop = targetTop;
    });
  }

  Widget _buildEmptyState() {
    return Container(
      padding: EdgeInsets.all(40),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),

            blurRadius: 10,

            offset: Offset(0, 5),
          ),
        ],
      ),

      child: Column(
        children: [
          Icon(
            Icons.group_off_rounded,

            size: 60,

            color: AppColors.primary.withOpacity(0.3),
          ),

          SizedBox(height: 16),

          Text(
            'Aucun utilisateur trouvé',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryDarker,
            ),
          ),

          SizedBox(height: 8),

          Text(
            _hasAdvancedFilter()
                ? 'Essayez de modifier les filtres pour voir plus d\'utilisateurs'
                : 'Revenez plus tard pour voir les nouveaux utilisateurs',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }

  Future<void> _loadProfileStatus() async {
    var completed = false;
    try {
      final profile = await AuthService.getProfile();
      if (!mounted) return;
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        completed = (data['profile_completed'] ?? false) == true;
      }
    } catch (_) {}

    // Fallback robuste: si des réponses existent déjÉ  en base, on considère
    // le profil questionnaire comme complété et on ne réaffiche plus le popup.
    if (!completed) {
      try {
        final answers = await UserService.getProfileAnswers();
        completed = answers.any((a) {
          final choice = (a['choice'] ?? '').toString().trim();
          final answerText = (a['answer_text'] ?? '').toString().trim();
          return choice.isNotEmpty || answerText.isNotEmpty;
        });
      } catch (_) {
        // ignore
      }
    }

    if (!mounted) return;
    setState(() {
      _profileCompleted = completed;
      _profileStatusLoaded = true;
    });
    _maybeShowPromo();
  }

  void _maybeShowPromo() {
    if (!mounted) return;
    if (_promoShown) return;
    if (!_profileStatusLoaded) return;
    if (_profileCompleted) return;
    _promoShown = true;
    _showPromoPopup();
  }

  Future<void> _connectPresence() async {
    try {
      final token = await ApiService.getAccessToken();
      if (token == null || token.isEmpty) return;
      final base = Uri.parse(Endpoints.baseUrl);
      final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
      final wsUri = Uri(
        scheme: wsScheme,
        host: base.host,
        port: base.hasPort ? base.port : (wsScheme == 'wss' ? 443 : 80),
        path: '/ws/presence/',
        queryParameters: {'token': token},
      );
      _presenceChannel?.sink.close();
      final socket = await WebSocket.connect(
        wsUri.toString(),
      ).timeout(Duration(seconds: 5));
      final channel = IOWebSocketChannel(socket);
      _presenceChannel = channel;
      channel.stream.listen(
        (_) {},
        onError: (_) {},
        onDone: () {},
        cancelOnError: true,
      );
    } catch (_) {
      // silence: presence is best-effort
    }
  }

  Widget _buildProfilesButton() {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.7), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(10),
        child: Image.asset(
          'assets/icon/3917698.png',
          fit: BoxFit.contain,
          color: AppColors.primary,
        ),
      ),
    );
  }

  Widget _buildUserStairItem(
    UserSummary user,
    UserSummary next,
    UserSummary next2,
  ) {
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Transform.translate(
          offset: Offset(26, -14),
          child: Transform.scale(
            scale: 0.86,
            child: _buildUserSliderCard(
              next2,
              isGhost: true,
              ghostOpacity: 0.24,
            ),
          ),
        ),
        Transform.translate(
          offset: Offset(12, -8),
          child: Transform.scale(
            scale: 0.93,
            child: _buildUserSliderCard(
              next,
              isGhost: true,
              ghostOpacity: 0.36,
            ),
          ),
        ),
        _buildUserSliderCard(user),
      ],
    );
  }

  Widget _buildUserSliderCard(
    UserSummary user, {
    bool isGhost = false,
    double ghostOpacity = 0.4,
  }) {
    final name = user.firstName.trim().isNotEmpty
        ? user.firstName.trim()
        : 'Pseudo';
    final sent = _sentInvitations.where((i) => i.toUser.id == user.id).toList();
    final invitation = sent.isNotEmpty ? sent.first : null;
    final status = invitation?.status;
    final url = _resolveAvatarUrl(user.profileImageUrl);

    Widget deckCard({
      required double width,
      required double height,
      required Widget child,
      double angle = 0,
      double opacity = 1.0,
    }) {
      return Transform.rotate(
        angle: angle,
        child: Opacity(
          opacity: opacity,
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFD80E78), Color(0xFFF2B1CB)],
              ),
              border: Border.all(
                color: Colors.white.withOpacity(0.9),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0xFFD80E78).withOpacity(0.22),
                  blurRadius: 20,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: child,
            ),
          ),
        ),
      );
    }

    Widget imagePlaceholder({double iconSize = 74}) {
      return Center(
        child: Icon(
          Icons.image_rounded,
          color: Color(0xFFF5F5F5),
          size: iconSize,
        ),
      );
    }

    // CORRECTION: Ajouter un overflow visible et un margin négatif pour éviter que la bordure ne coupe la photo
    Widget imageWidget = Container(
      color: Colors.white.withOpacity(0.16),
      child: imagePlaceholder(),
    );

    if (url != null && url.isNotEmpty) {
      imageWidget = Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: Colors.white.withOpacity(0.16),
          child: imagePlaceholder(),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: GestureDetector(
        onTap: isGhost
            ? null
            : () {
                Navigator.push(
                  context,
                  PageRouteBuilder(
                    pageBuilder: (context, animation, secondaryAnimation) {
                      return FadeTransition(
                        opacity: animation,
                        child: PublicProfileScreen(
                          user: user,
                          hasMatch: _matches.any(
                            (m) => m.partner.id == user.id,
                          ),
                        ),
                      );
                    },
                    transitionDuration: Duration(milliseconds: 500),
                  ),
                );
              },
        child: LayoutBuilder(
          builder: (context, constraints) {
            // CORRECTION: Les cartes utilisateur s'adaptent É  l'écran sans dépasser
            final rawMaxHeight = constraints.maxHeight;
            final screenHeight = MediaQuery.of(context).size.height;
            final screenWidth = MediaQuery.of(context).size.width;

            // Calculer les dimensions en pourcentage de l'écran
            final bottomNavHeight =
                80.0 + MediaQuery.of(context).padding.bottom;
            final appBarHeight = 80.0;
            final topPadding = MediaQuery.of(context).padding.top;
            // final availableScreenHeight = screenHeight - appBarHeight - bottomNavHeight - topPadding - 30;
            final availableScreenHeight =
                screenHeight - appBarHeight - bottomNavHeight - topPadding - 30;
            final availableScreenWidth =
                screenWidth - 28; // marge de 14 de chaque côté

            // Augmenter la hauteur de la carte utilisateur pour mieux afficher
            // la photo, le nom, le bouton et le texte d'aide.
            const ghostCardHeightRatio = 0.34;
            const mainCardHeightRatio = 0.86;
            final defaultHeight = isGhost
                ? availableScreenHeight * ghostCardHeightRatio
                : availableScreenHeight * mainCardHeightRatio;
            final fallbackHeight = availableScreenHeight * mainCardHeightRatio;

            // Vérification plus complète des dimensions invalides
            double maxHeight;
            if (rawMaxHeight.isFinite &&
                rawMaxHeight > availableScreenHeight * 0.4 &&
                rawMaxHeight < screenHeight) {
              maxHeight = rawMaxHeight;
            } else {
              maxHeight = fallbackHeight;
            }

            // CORRECTION: Ajuster l'échelle pour un meilleur affichage
            double scale =
                maxHeight / (availableScreenHeight * mainCardHeightRatio);
            if (scale < 0.68) scale = 0.68;
            if (scale > 1.08) scale = 1.08;

            final nameBoxHeight = 30 * scale;
            // Réduire les espaces sous la photo et autour du bouton
            // pour laisser apparaître le texte d'astuce en bas.
            final spacerA = 4 * scale;
            final spacerB = 6 * scale;
            const buttonHeight = 48.0;
            final infoBlockHeight = isGhost
                ? 0.0
                : (nameBoxHeight +
                      spacerA +
                      spacerB +
                      buttonHeight +
                      24); // +24 pour le texte d'astuce
            // CORRECTION: Réduire légèrement la hauteur de la photo pour un meilleur affichage
            final minPhotoHeight = isGhost
                ? availableScreenHeight * 0.18
                : availableScreenHeight * 0.40;
            final maxPhotoHeight = isGhost
                ? availableScreenHeight * 0.30
                : availableScreenHeight * 0.56;
            double photoHeight = maxHeight - infoBlockHeight;
            if (photoHeight < minPhotoHeight) photoHeight = minPhotoHeight;
            if (photoHeight > maxPhotoHeight) photoHeight = maxPhotoHeight;

            final nameFontSize = 20 * scale;

            return Column(
              mainAxisSize: MainAxisSize.max,
              children: [
                SizedBox(
                  height: photoHeight,
                  child: Opacity(
                    opacity: isGhost ? ghostOpacity : 1.0,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final usableWidth = constraints.maxWidth;
                        final screenWidth = MediaQuery.of(context).size.width;
                        // CORRECTION: Ajuster la largeur de la photo pour un meilleur affichage
                        double frontWidth = usableWidth * 0.78;
                        if (frontWidth < screenWidth * 0.48)
                          frontWidth = screenWidth * 0.48;
                        if (frontWidth > screenWidth * 0.78)
                          frontWidth = screenWidth * 0.78;
                        final frontHeight = frontWidth * 1.30;
                        final rearWidth = frontWidth * 0.82;
                        final rearHeight = frontHeight * 0.82;

                        return Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            Transform.translate(
                              offset: Offset(-28, -28),
                              child: deckCard(
                                width: rearWidth,
                                height: rearHeight,
                                angle: -0.10,
                                opacity: 0.88,
                                child: SizedBox.shrink(),
                              ),
                            ),
                            Transform.translate(
                              offset: Offset(24, -16),
                              child: deckCard(
                                width: rearWidth,
                                height: rearHeight,
                                angle: 0.08,
                                opacity: 0.92,
                                child: SizedBox.shrink(),
                              ),
                            ),
                            deckCard(
                              width: frontWidth,
                              height: frontHeight,
                              child: imageWidget,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (!isGhost) ...[
                  SizedBox(height: spacerA),
                  AnimatedBuilder(
                    animation: _cardInfoAnimation,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _cardInfoAnimation.value,
                        child: child,
                      );
                    },
                    child: Column(
                      children: [
                        SizedBox(
                          height: nameBoxHeight,
                          child: Center(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: nameFontSize,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFB20A65),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: spacerB),
                        SizedBox(
                          height: buttonHeight,
                          child: Center(
                            child: _buildUserActionButton(
                              user,
                              invitation,
                              status,
                            ),
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Astuce: Faites un appui long pour fermer',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildUserCard(UserSummary user) {
    final name = '${user.firstName} ${user.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final sent = _sentInvitations.where((i) => i.toUser.id == user.id).toList();

    final invitation = sent.isNotEmpty ? sent.first : null;

    final status = invitation?.status;

    return AnimatedContainer(
      duration: Duration(milliseconds: 300),

      margin: EdgeInsets.only(bottom: 12),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),

            blurRadius: 15,

            offset: Offset(0, 5),
          ),
        ],
      ),

      child: ListTile(
        contentPadding: EdgeInsets.all(16),

        leading: _buildUserAvatar(user),

        title: Text(
          name.isNotEmpty ? name : 'Utilisateur',

          style: TextStyle(
            fontWeight: FontWeight.bold,

            fontSize: 16,

            color: Color(0xFF4A148C),
          ),
        ),

        trailing: ConstrainedBox(
          constraints: BoxConstraints(minWidth: 0, maxWidth: 120),

          child: Align(
            alignment: Alignment.centerRight,

            child: _buildUserActionButton(user, invitation, status),
          ),
        ),

        onTap: () {
          Navigator.push(
            context,

            PageRouteBuilder(
              pageBuilder: (context, animation, secondaryAnimation) {
                return FadeTransition(
                  opacity: animation,

                  child: PublicProfileScreen(
                    user: user,
                    hasMatch: _matches.any((m) => m.partner.id == user.id),
                  ),
                );
              },

              transitionDuration: Duration(milliseconds: 500),
            ),
          );
        },
      ),
    );
  }

  Widget _buildUserAvatar(UserSummary user) {
    final name = '${user.firstName} ${user.lastName}'.trim();

    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    final url = _resolveAvatarUrl(user.profileImageUrl);

    return Container(
      width: 50,

      height: 50,

      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,

          end: Alignment.bottomCenter,

          colors: [AppColors.bg, AppColors.bgLight],
        ),

        shape: BoxShape.circle,

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.3),

            blurRadius: 8,

            offset: Offset(0, 3),
          ),
        ],
      ),

      child: ClipOval(
        child: url != null
            ? Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: 300,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) {
                    return child;
                  }
                  return Container(
                    color: Colors.grey.shade200,
                    child: Center(
                      child: Text(
                        initial,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ),
                  );
                },
                errorBuilder: (context, error, stackTrace) {
                  return Center(
                    child: Text(
                      initial,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  );
                },
              )
            : Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildStatusChip(String status) {
    final Map<String, Map<String, dynamic>> statusConfig = {
      'pending': {
        'color': Colors.orange,

        'icon': Icons.pending_rounded,

        'text': 'En attente',
      },

      'accepted': {
        'color': Colors.green,

        'icon': Icons.check_circle_rounded,

        'text': 'Acceptée',
      },

      'rejected': {
        'color': Colors.red,

        'icon': Icons.cancel_rounded,

        'text': 'Rejetée',
      },

      'canceled': {
        'color': Colors.grey,

        'icon': Icons.block_rounded,

        'text': 'Annulée',
      },
    };

    final config =
        statusConfig[status] ??
        statusConfig['canceled'] ??
        {'color': Colors.grey, 'icon': Icons.block_rounded, 'text': 'Annulée'};

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),

      decoration: BoxDecoration(
        color: config['color'].withOpacity(0.1),

        borderRadius: BorderRadius.circular(20),

        border: Border.all(color: config['color'].withOpacity(0.3)),
      ),

      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: [
          Icon(config['icon'], size: 14, color: config['color']),

          SizedBox(width: 6),

          Text(
            config['text'],

            style: TextStyle(
              fontSize: 12,

              fontWeight: FontWeight.w600,

              color: config['color'],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,

    required Color color,

    required VoidCallback onPressed,

    required String tooltip,
  }) {
    return AnimatedContainer(
      duration: Duration(milliseconds: 300),

      decoration: BoxDecoration(
        color: color.withOpacity(0.1),

        shape: BoxShape.circle,

        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.2),

            blurRadius: 5,

            offset: Offset(0, 2),
          ),
        ],
      ),

      child: IconButton(
        icon: Icon(icon, color: color),

        onPressed: onPressed,

        tooltip: tooltip,

        splashRadius: 20,
      ),
    );
  }

  Widget _buildUserActionButton(
    UserSummary user,
    Invitation? invitation,
    String? status,
  ) {
    ButtonStyle pillStyle(Color color) {
      return ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        minimumSize: Size(130, 40),
      );
    }

    // Si une invitation existe, afficher seulement le status, pas le bouton LoveCheck
    if (invitation != null || status != null) {
      final effectiveStatus = status ?? 'pending';
      return _buildStatusChip(effectiveStatus);
    }

    // Si pas d'invitation, afficher le bouton LoveCheck
    return ElevatedButton(
      onPressed: () => _inviteUser(user),
      style: pillStyle(Color(0xFFD80E78)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.favorite, size: 16),
            SizedBox(width: 6),
            Text(
              'LoveCheck',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  String? _resolveAvatarUrl(String? url) {
    if (url == null || url.isEmpty) return null;

    if (url.startsWith('http://') || url.startsWith('https://')) return url;

    var rel = url;

    if (rel.startsWith('/media/')) {
      rel = rel.substring('/media/'.length);
    } else if (rel.startsWith('media/')) {
      rel = rel.substring('media/'.length);
    } else if (rel.startsWith('/')) {
      rel = rel.substring(1);
    }

    return Endpoints.mediaProxy(rel);
  }

  Future<void> _inviteUser(UserSummary user) async {
    // Recharger le statut du profil pour s'assurer que les données sont É  jour
    var profileCompleted = _profileCompleted;

    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        profileCompleted = (data['profile_completed'] ?? false) == true;
      }

      // Fallback robuste: si des réponses existent déjÉ  en base, on considère
      // le profil questionnaire comme complété
      if (!profileCompleted) {
        final answers = await UserService.getProfileAnswers();
        profileCompleted = answers.any((a) {
          final choice = (a['choice'] ?? '').toString().trim();
          final answerText = (a['answer_text'] ?? '').toString().trim();
          return choice.isNotEmpty || answerText.isNotEmpty;
        });
      }
    } catch (e) {
      // En cas d'erreur, utiliser la valeur existante
      profileCompleted = _profileCompleted;
    }

    // Vérifier si l'utilisateur a complété son questionnaire
    if (!profileCompleted) {
      if (!mounted) return;

      final shouldFill = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Questionnaire requis',
            style: TextStyle(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'Veuillez remplir votre questionnaire avant de pouvoir faire un match avec un utilisateur.',
            style: TextStyle(fontSize: 15),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Annuler', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text('Remplir le questionnaire'),
            ),
          ],
        ),
      );

      if (shouldFill == true) {
        if (!mounted) return;
        Navigator.pushNamed(context, '/user-questions');
      }
      return;
    }

    try {
      if (_currentUserId != null && user.id == _currentUserId) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Vous ne pouvez pas vous inviter vous-même.'),

            backgroundColor: Colors.orange,

            behavior: SnackBarBehavior.floating,

            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        );

        return;
      }

      final name = '${user.firstName} ${user.lastName}'
          .trim()
          .replaceAll('-', ' ')
          .replaceAll('  ', ' ');

      final ok = await showDialog<bool>(
        context: context,

        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),

          title: Text(
            'LoveCheck',

            style: TextStyle(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.bold,
            ),
          ),

          content: Text(
            'Voulez-vous faire un LoveCheck avec ${name.isNotEmpty ? name : 'cet utilisateur'} ?',

            style: TextStyle(fontSize: 15),
          ),

          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),

              child: Text('Non', style: TextStyle(color: Colors.grey)),
            ),

            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),

              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,

                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),

              child: Text('Oui'),
            ),
          ],
        ),
      );

      if (ok != true) return;

      final alreadySent = _sentInvitations.any(
        (i) => i.toUser.id == user.id && i.status.toLowerCase() == 'pending',
      );

      if (alreadySent) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Invitation déjÉ  envoyée É  ${user.firstName}.'),

            backgroundColor: Colors.orange,

            behavior: SnackBarBehavior.floating,

            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        );

        return;
      }

      await UserService.sendInvitation(user.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invitation envoyée à ${user.firstName} ??'),

          backgroundColor: Colors.green,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );

      await _loadUsers();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    }
  }

  Future<void> _cancelInvitation(Invitation invitation) async {
    try {
      await UserService.respondInvitation(invitation.id, 'canceled');

      if (!mounted) return;

      await _loadUsers();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invitation annulée'),

          backgroundColor: Colors.green,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    }
  }

  Future<void> _respondInvitation(Invitation invitation, String action) async {
    try {
      final data = await UserService.respondInvitation(invitation.id, action);

      if (!mounted) return;

      await _loadUsers();

      final msg = action == 'accepted'
          ? 'Invitation acceptée ??'
          : 'Invitation refusée';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),

          backgroundColor: Colors.green,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );

      if (action == 'accepted') {
        _showCelebrationPopup();

        final matchId = (data['match_id'] as num?)?.toInt();

        final partnerId = (data['partner_id'] as num?)?.toInt();

        if (matchId != null) {
          await _loadMatches();

          final partner = invitation.fromUser.id == _currentUserId
              ? invitation.toUser
              : invitation.fromUser;

          _showMatchChoice(matchId, partnerId, partner);
        }
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    }
  }

  void _showInvitationsSheet(dynamic _homeKey) {
    _homeKey.currentState?.showInvitationsSheet();
  }

  void showInvitationsSheet() {
    final received = _receivedInvitations;

    final sent = _sentInvitations;

    showModalBottomSheet(
      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,

          minChildSize: 0.3,

          maxChildSize: 0.9,

          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white,

                borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
              ),

              child: ListView(
                controller: scrollController,

                padding: EdgeInsets.all(20),

                children: [
                  if (received.isEmpty && sent.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),

                      child: Center(
                        child: Text(
                          'Aucune invitation',

                          style: TextStyle(
                            fontSize: 16,

                            fontWeight: FontWeight.w600,

                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ),

                  if (received.isNotEmpty) ...[
                    Text(
                      'Invitations reçues',

                      style: TextStyle(
                        fontSize: 18,

                        fontWeight: FontWeight.bold,

                        color: AppColors.primaryDark,
                      ),
                    ),

                    SizedBox(height: 12),

                    ...received
                        .map((i) => _buildInvitationCard(i, true))
                        .toList(),

                    SizedBox(height: 16),
                  ],

                  if (sent.isNotEmpty) ...[
                    Text(
                      'Invitations envoyées',

                      style: TextStyle(
                        fontSize: 18,

                        fontWeight: FontWeight.bold,

                        color: AppColors.primaryDark,
                      ),
                    ),

                    SizedBox(height: 12),

                    ...sent.map((i) => _buildInvitationCard(i, false)).toList(),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCelebrationPopup() {
    showGeneralDialog(
      context: context,

      barrierDismissible: true,

      barrierLabel: 'celebration',

      barrierColor: Colors.black.withOpacity(0.35),

      transitionDuration: Duration(milliseconds: 350),

      pageBuilder: (_, __, ___) {
        return Center(
          child: Material(
            color: Colors.transparent,

            child: Container(
              width: MediaQuery.of(context).size.width * 0.8,

              padding: EdgeInsets.all(20),

              decoration: BoxDecoration(
                color: Colors.white,

                borderRadius: BorderRadius.circular(24),

                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),

                    blurRadius: 25,

                    offset: Offset(0, 10),
                  ),
                ],
              ),

              child: Column(
                mainAxisSize: MainAxisSize.min,

                children: [
                  Text(
                    'Love Match !',

                    style: TextStyle(
                      fontSize: 22,

                      fontWeight: FontWeight.bold,

                      color: AppColors.primaryDark,
                    ),
                  ),

                  SizedBox(height: 10),

                  Text(
                    'Invitation acceptée avec succès.',

                    textAlign: TextAlign.center,

                    style: TextStyle(fontSize: 14, color: Colors.black54),
                  ),

                  SizedBox(height: 16),

                  Container(
                    width: 160,

                    height: 60,

                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFFA726), AppColors.primary],

                        begin: Alignment.centerLeft,

                        end: Alignment.centerRight,
                      ),

                      borderRadius: BorderRadius.circular(18),
                    ),

                    child: Center(
                      child: Text('...', style: TextStyle(fontSize: 22)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },

      transitionBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        );

        return FadeTransition(
          opacity: animation,

          child: ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),

            child: child,
          ),
        );
      },
    );
  }

  Future<void> _loadNotificationsForAutoOpen() async {
    if (_autoOpenedMatch) return;

    try {
      if (_loadingMatches) {
        await _loadMatches();
      }

      final list = await UserService.getNotifications();

      if (!mounted) return;

      final pending = list.firstWhere(
        (n) =>
            !n.isRead &&
            n.type == 'system' &&
            (n.data?['match_id'] != null) &&
            (n.data?['event']?.toString() != 'match_scored') &&
            !_dismissedMatchIds.contains(
              int.tryParse(n.data?['match_id']?.toString() ?? ''),
            ),

        orElse: () => AppNotification(
          id: 0,

          title: '',

          message: '',

          type: '',

          isRead: true,

          createdAt: '',
        ),
      );

      final matchId = int.tryParse(pending.data?['match_id']?.toString() ?? '');

      final partnerId = int.tryParse(
        pending.data?['partner_id']?.toString() ?? '',
      );

      if (matchId != null && partnerId != null && matchId > 0) {
        if (_completedMatchIds.contains(matchId)) {
          return;
        }
        if (_completedPartnerIds.contains(partnerId)) {
          _dismissedMatchIds.add(matchId);
          return;
        }

        _autoOpenedMatch = true;

        final partner = _findPartnerById(partnerId);

        _showMatchChoice(matchId, partnerId, partner);
      }
    } catch (_) {
      // ignore
    }
  }

  UserSummary _findPartnerById(int id) {
    try {
      return _users.firstWhere((u) => u.id == id);
    } catch (_) {
      return UserSummary(
        id: id,

        email: '',

        firstName: '',

        lastName: '',

        gender: null,

        profileImageUrl: null,

        coverImageUrl: null,
      );
    }
  }

  Future<void> _showMatchChoice(
    int matchId,
    int? partnerId,
    UserSummary partner,
  ) async {
    if (partnerId != null && _completedPartnerIds.contains(partnerId)) {
      _dismissedMatchIds.add(matchId);
      return;
    }
    if (_completedMatchIds.contains(matchId)) {
      return;
    }
    final partnerName = '${partner.firstName} ${partner.lastName}'
        .trim()
        .replaceAll('-', ' ')
        .replaceAll('  ', ' ');
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Love Match'),
        content: Text(
          'Faire un love match ? Voulez-vous répondre aux questions de love match avec ${partnerName.isNotEmpty ? partnerName : 'ce partenaire'} ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Non'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Oui'),
          ),
        ],
      ),
    );
    if (go == true) {
      await _openMatchForm(matchId, partner);
    } else {
      _dismissedMatchIds.add(matchId);
    }
  }

  Future<DateTime?> _pickSchedule() async {
    final now = DateTime.now();

    final date = await showDatePicker(
      context: context,

      initialDate: now,

      firstDate: now,

      lastDate: now.add(Duration(days: 365)),
    );

    if (date == null) return null;

    final time = await showTimePicker(
      context: context,

      initialTime: TimeOfDay.fromDateTime(now.add(Duration(minutes: 5))),
    );

    if (time == null) return null;

    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _openMatchForm(int matchId, UserSummary partner) async {
    if (_completedMatchIds.contains(matchId)) {
      return;
    }

    _dismissedMatchIds.add(matchId);

    final completed = await Navigator.push<bool>(
      context,

      MaterialPageRoute(
        builder: (_) => MatchGuessScreen(matchId: matchId, partner: partner),
      ),
    );

    await _loadMatches();
    if (completed == true) return;
  }

  void _maybeShowMatchResults() {
    if (!mounted || _matchResultOpen) return;
    if (_matches.isEmpty) return;

    MatchScore? candidate;
    for (final m in _matches) {
      if (!m.completedForUser) continue;
      if (m.resultSeenForUser) continue;
      if (m.status != 'scored') continue;
      if (_shownMatchResultIds.contains(m.id)) continue;
      if (m.scoreForUser == null &&
          m.scoreForPartner == null &&
          m.scoreGlobal == null)
        continue;
      candidate = m;
      break;
    }

    if (candidate == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _matchResultOpen) return;
      _showMatchResultPopup(candidate!);
    });
  }

  double? _normalizeScore(double? score) {
    if (score == null) return null;
    if (score <= 1) return score * 100;
    return score;
  }

  String _formatScoreLabel(double? score) {
    final value = _normalizeScore(score);
    if (value == null) return '--';
    return '${value.round()}%';
  }

  String _buildShareMessage({
    required String meName,
    required String partnerName,
    required double? myScore,
    required double? partnerScore,
  }) {
    const appLink = 'https://votre-lien-app.com';
    final myLabel = _formatScoreLabel(myScore);
    final partnerLabel = _formatScoreLabel(partnerScore);
    return 'Love Match ! $meName ($myLabel) et $partnerName ($partnerLabel) ??\n'
        'Rejoins-nous sur LoveCheck : $appLink';
  }

  Future<void> _shareOnWhatsApp(String message) async {
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(message)}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw 'Impossible d\'ouvrir WhatsApp';
    }
  }

  Future<void> _shareOnFacebook(String message) async {
    const appLink = 'https://votre-lien-app.com';
    final uri = Uri.https('www.facebook.com', '/sharer/sharer.php', {
      'u': appLink,
      'quote': message,
    });
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw 'Impossible d\'ouvrir Facebook';
    }
  }

  void _showShareOptions({
    required String meName,
    required String partnerName,
    required double? myScore,
    required double? partnerScore,
  }) {
    final message = _buildShareMessage(
      meName: meName,
      partnerName: partnerName,
      myScore: myScore,
      partnerScore: partnerScore,
    );
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 12),
              Container(
                width: 48,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(height: 16),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.green.withOpacity(0.15),
                  child: Image.asset(
                    'assets/icon/whatsapp.png',
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                  ),
                ),
                title: Text('Partager sur WhatsApp'),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    await _shareOnWhatsApp(message);
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(e.toString()),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.blue.withOpacity(0.15),
                  child: Image.asset(
                    'assets/icon/logo-facebook-facebook-logo-png-transparent-svg-vector-bie-supply-18.png',
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                  ),
                ),
                title: Text('Partager sur Facebook'),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    await _shareOnFacebook(message);
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(e.toString()),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                },
              ),
              SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  String _buildCongratsMessage(double? myScore, double? partnerScore) {
    final myValue = _normalizeScore(myScore) ?? 0;
    final partnerValue = _normalizeScore(partnerScore) ?? 0;
    final avg = (myValue + partnerValue) / 2;

    if (avg >= 90) {
      return 'Compatibilite exceptionnelle ! Vous etes faits l\'un pour l\'autre.';
    }
    if (avg >= 75) {
      return 'Super compatibilite ! Continuez a nourrir cette belle connexion.';
    }
    if (avg >= 60) {
      return 'Belle harmonie ! Vous avez de tres bons points communs.';
    }
    if (avg >= 45) {
      return 'Compatibilite correcte. Discutez encore pour mieux vous decouvrir.';
    }
    return 'Compatibilite fragile. Prenez le temps d\'echanger et de vous comprendre.';
  }

  Widget _buildMatchAvatar({
    required String name,
    required String? avatarUrl,
    required Color borderColor,
  }) {
    final cleanedName = name
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ')
        .trim();
    final trimmed = cleanedName.trim();
    final parts = trimmed.isEmpty ? <String>[] : trimmed.split(RegExp(r'\s+'));
    final initials = parts.isEmpty
        ? '?'
        : parts
              .take(2)
              .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
              .join();
    final resolved = _resolveAvatarUrl(avatarUrl);
    return Container(
      width: 82,
      height: 82,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor.withOpacity(0.8), width: 2),
        boxShadow: [
          BoxShadow(
            color: borderColor.withOpacity(0.3),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipOval(
        child: resolved == null
            ? Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFD80E78), Color(0xFFF2B1CB)],
                  ),
                ),
                child: Center(
                  child: Text(
                    initials,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontSize: 28,
                    ),
                  ),
                ),
              )
            : Image.network(
                resolved,
                fit: BoxFit.cover,
                width: 82,
                height: 82,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFD80E78), Color(0xFFF2B1CB)],
                      ),
                    ),
                    child: Center(
                      child: Text(
                        initials,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          fontSize: 28,
                        ),
                      ),
                    ),
                  );
                },
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    color: Colors.white,
                    child: Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(borderColor),
                        strokeWidth: 2,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  List<Widget> _buildFestiveDecor() {
    final confettiColor = Colors.white.withOpacity(0.28);
    return [
      Positioned(
        top: 20,
        left: 18,
        child: AnimatedBuilder(
          animation: _celebratePulse,
          builder: (context, child) {
            return Transform.scale(
              scale: 1.0 + ((_celebratePulse.value - 1.0) * 1.2),
              child: child,
            );
          },
          child: Icon(Icons.auto_awesome, color: confettiColor, size: 18),
        ),
      ),
      Positioned(
        top: 56,
        right: 24,
        child: AnimatedBuilder(
          animation: _celebratePulse,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(0, (_celebratePulse.value - 1.0) * 10),
              child: child,
            );
          },
          child: Icon(Icons.celebration, color: confettiColor, size: 18),
        ),
      ),
      Positioned(
        bottom: 96,
        left: 20,
        child: AnimatedBuilder(
          animation: _celebratePulse,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(0, (1.0 - _celebratePulse.value) * 12),
              child: child,
            );
          },
          child: Icon(Icons.auto_awesome, color: confettiColor, size: 16),
        ),
      ),
      Positioned(
        bottom: 62,
        right: 28,
        child: AnimatedBuilder(
          animation: _celebratePulse,
          builder: (context, child) {
            return Transform.scale(
              scale: 1.0 + ((_celebratePulse.value - 1.0) * 1.1),
              child: child,
            );
          },
          child: Icon(Icons.favorite, color: confettiColor, size: 14),
        ),
      ),
    ];
  }

  void _showMatchResultPopup(MatchScore match) {
    _matchResultOpen = true;
    _celebrateController.repeat(reverse: true);

    final myName = (_currentUserName ?? '').trim().isEmpty
        ? 'Vous'
        : _currentUserName!
              .trim()
              .replaceAll('-', '')
              .replaceAll('  ', ' ')
              .trim();
    final partnerName = '${match.partner.firstName} ${match.partner.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ')
        .trim();

    final myScore = match.scoreForUser ?? match.scoreGlobal ?? match.scoreA;
    final partnerScore =
        match.scoreForPartner ?? match.scoreGlobal ?? match.scoreB;
    final congratsMessage = _buildCongratsMessage(myScore, partnerScore);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'match-result',
      barrierColor: Colors.black.withOpacity(0.5),
      transitionDuration: Duration(milliseconds: 350),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 22),
              padding: EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.primary.withOpacity(0.95),
                    AppColors.primaryDark.withOpacity(0.95),
                    AppColors.primaryDarker.withOpacity(0.95),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.25),
                    blurRadius: 24,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ..._buildFestiveDecor(),
                  Positioned(
                    top: -18,
                    right: -8,
                    child: AnimatedBuilder(
                      animation: _celebratePulse,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: _celebratePulse.value,
                          child: Opacity(opacity: 0.25, child: child),
                        );
                      },
                      child: Icon(
                        Icons.favorite,
                        color: Colors.white,
                        size: 64,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -12,
                    left: -6,
                    child: AnimatedBuilder(
                      animation: _celebratePulse,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: 1.1 - (_celebratePulse.value - 0.95),
                          child: Opacity(opacity: 0.2, child: child),
                        );
                      },
                      child: Icon(
                        Icons.favorite,
                        color: Colors.white,
                        size: 52,
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Match termine !',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      // SizedBox(height: 6),
                      // Text(
                      //   'Vous etes compatibles',
                      //   textAlign: TextAlign.center,
                      //   style: TextStyle(color: Colors.white.withOpacity(0.9)),
                      // ),
                      SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Column(
                            children: [
                              _buildMatchAvatar(
                                name: myName,
                                avatarUrl:
                                    (_currentUserProfileUrl != null &&
                                        _currentUserProfileUrl!.isNotEmpty)
                                    ? _currentUserProfileUrl
                                    : null,
                                borderColor: Colors.white,
                              ),
                              SizedBox(height: 8),
                              Text(
                                myName,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                _formatScoreLabel(myScore),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            children: [
                              _buildMatchAvatar(
                                name: partnerName.isEmpty
                                    ? 'Partenaire'
                                    : partnerName,
                                avatarUrl:
                                    (match.partner.profileImageUrl != null &&
                                        match
                                            .partner
                                            .profileImageUrl!
                                            .isNotEmpty)
                                    ? match.partner.profileImageUrl
                                    : null,
                                borderColor: Colors.white,
                              ),
                              SizedBox(height: 8),
                              Text(
                                partnerName.isEmpty
                                    ? 'Partenaire'
                                    : partnerName,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                _formatScoreLabel(partnerScore),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      SizedBox(height: 16),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.25),
                          ),
                        ),
                        child: Text(
                          congratsMessage,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                Navigator.pop(context);
                                try {
                                  final convo =
                                      await UserService.createConversation(
                                        match.partner.id,
                                      );
                                  if (!mounted) return;
                                  final isOnline = _onlineFriends.any(
                                    (f) => f.id == match.partner.id,
                                  );
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ChatDetailScreen(
                                        conversationId: convo.id,
                                        partner: convo.partner,
                                        scoreGlobal: myScore,
                                        isOnline: isOnline,
                                      ),
                                    ),
                                  );
                                } catch (e) {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Impossible d\'ouvrir la discussion: $e',
                                      ),
                                      backgroundColor: Colors.red,
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppColors.primaryDark,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                              ),
                              child: Text('Super !'),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                _showShareOptions(
                                  meName: myName,
                                  partnerName: partnerName.isEmpty
                                      ? 'Partenaire'
                                      : partnerName,
                                  myScore: myScore,
                                  partnerScore: partnerScore,
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withOpacity(0.7),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                              ),
                              icon: Icon(
                                Icons.share,
                                color: Colors.white,
                                size: 16,
                              ),
                              label: Text(
                                'Partager',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1.0).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            ),
            child: child,
          ),
        );
      },
    ).then((_) {
      _shownMatchResultIds.add(match.id);
      unawaited(UserService.markMatchResultSeen(match.id).catchError((_) {}));
      _matchResultOpen = false;
      if (_celebrateController.isAnimating) {
        _celebrateController.stop();
      }
    });
  }

  void _maybeShowInvitationPopup() {
    if (!mounted || _invitePopupShown) return;

    if (_receivedInvitations.isEmpty) return;

    final pending = _receivedInvitations
        .where((i) => i.status == 'pending')
        .toList();

    if (pending.isEmpty) return;

    final invitation = pending.first;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _invitePopupShown) return;

      _invitePopupShown = true;

      _showInvitationPopup(invitation);
    });
  }

  void _showInvitationPopup(Invitation invitation) {
    final sender = invitation.fromUser;

    final name = '${sender.firstName} ${sender.lastName}'
        .trim()
        .replaceAll('-', ' ')
        .replaceAll('  ', ' ');
    final avatarUrl = _resolveAvatarUrl(sender.profileImageUrl);

    showDialog(
      context: context,

      barrierDismissible: false,

      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: Text(
          'Love Match',

          style: TextStyle(
            color: AppColors.primaryDark,
            fontWeight: FontWeight.bold,
          ),
        ),

        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                AnimatedBuilder(
                  animation: _waveAnimation,
                  builder: (context, child) {
                    return Transform.scale(
                      scale: 1 + (_waveAnimation.value * 0.08),
                      child: Opacity(opacity: 0.25, child: child),
                    );
                  },
                  child: Icon(
                    Icons.favorite,
                    color: AppColors.primary,
                    size: 68,
                  ),
                ),
                Positioned(
                  top: -10,
                  right: -6,
                  child: AnimatedBuilder(
                    animation: _waveAnimation,
                    builder: (context, child) {
                      return Transform.rotate(
                        angle: _waveAnimation.value * 0.4,
                        child: Opacity(opacity: 0.4, child: child),
                      );
                    },
                    child: Icon(
                      Icons.favorite,
                      color: AppColors.primary,
                      size: 32,
                    ),
                  ),
                ),
                Positioned(
                  bottom: -8,
                  left: -8,
                  child: AnimatedBuilder(
                    animation: _waveAnimation,
                    builder: (context, child) {
                      return Transform.rotate(
                        angle: -_waveAnimation.value * 0.4,
                        child: Opacity(opacity: 0.35, child: child),
                      );
                    },
                    child: Icon(
                      Icons.favorite,
                      color: AppColors.primary,
                      size: 28,
                    ),
                  ),
                ),
                CircleAvatar(
                  radius: 38,
                  backgroundColor: Colors.white,
                  backgroundImage: avatarUrl != null
                      ? NetworkImage(avatarUrl)
                      : null,
                  child: avatarUrl == null
                      ? Text(
                          name.isEmpty ? '?' : name[0].toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                            fontSize: 22,
                          ),
                        )
                      : null,
                ),
              ],
            ),
            SizedBox(height: 14),
            Text(
              'Faire un love match ? Voulez-vous répondre aux questions de love match avec ${name.isNotEmpty ? name : 'ce partenaire'} ?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15),
            ),
          ],
        ),

        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },

            child: Text('Non', style: TextStyle(color: Colors.black)),
          ),

          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);

              try {
                final data = await UserService.respondInvitation(
                  invitation.id,
                  'accepted',
                );

                final matchId = (data['match_id'] as num?)?.toInt() ?? 0;

                if (_completedPartnerIds.contains(sender.id)) {
                  return;
                }

                if (matchId > 0) {
                  await _openMatchForm(matchId, sender);
                  return;
                }

                await _loadMatches();
              } catch (_) {}

              final match = _matches.firstWhere(
                (m) => m.partner.id == sender.id && !m.completedForUser,

                orElse: () => MatchScore(
                  id: 0,

                  partner: sender,

                  scoreA: null,

                  scoreB: null,

                  scoreGlobal: null,

                  status: '',

                  completedForUser: false,

                  scheduledForUser: null,
                ),
              );

              if (match.id == 0) {
                if (!mounted) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Le questionnaire n\'est pas encore disponible.',
                    ),

                    backgroundColor: Colors.orange,
                  ),
                );

                return;
              }

              await _openMatchForm(match.id, sender);
            },

            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,

              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            child: Text('Oui', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class WelcomeHelpScreen extends StatelessWidget {
  const WelcomeHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cards = <_HelpCardData>[
      _HelpCardData(
        icon: Icons.favorite_rounded,
        title: 'Bienvenue sur YouLuve',
        description:
            'Commencez votre experience: completez votre profil, invitez votre partenaire et comparez vos reponses.',
        color: AppColors.primary,
      ),
      const _HelpCardData(
        icon: Icons.login_rounded,
        title: 'Creer votre compte',
        description:
            'Cliquez sur commencer le test et remplissez le formulaire pour demarrer.',
        color: Color(0xFF0E7B48),
      ),
      const _HelpCardData(
        icon: Icons.question_answer_rounded,
        title: 'Repondez aux questions',
        description:
            'Dans l onglet Profil, repondez honnetement au questionnaire.',
        color: Color(0xFFB71C8B),
      ),
      const _HelpCardData(
        icon: Icons.person_add_alt_1_rounded,
        title: 'Invitez votre partenaire',
        description:
            'Envoyez une invitation pour qu il/elle reponde aussi aux questions.',
        color: Color(0xFFE65100),
      ),
      const _HelpCardData(
        icon: Icons.insights_rounded,
        title: 'Decouvrez votre score',
        description:
            'Recevez ensuite une analyse detaillee de votre compatibilite.',
        color: Color(0xFFC62828),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Aide'),
        centerTitle: true,
        backgroundColor: AppColors.primary,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF7FC), Color(0xFFFFEEF8), Colors.white],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth < 430 ? 1 : 2;
            final mainAxisExtent = crossAxisCount == 1 ? 190.0 : 250.0;
            return GridView.builder(
              padding: EdgeInsets.fromLTRB(14, 16, 14, 22),
              itemCount: cards.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 10,
                mainAxisSpacing: 12,
                mainAxisExtent: mainAxisExtent,
              ),
              itemBuilder: (context, index) {
                final card = cards[index];
                return Container(
                  padding: EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: card.color.withOpacity(0.2)),
                    boxShadow: [
                      BoxShadow(
                        color: card.color.withOpacity(0.1),
                        blurRadius: 10,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: card.color.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(card.icon, color: card.color, size: 24),
                      ),
                      SizedBox(height: 10),
                      Text(
                        card.title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: Color(0xFF2A1548),
                        ),
                      ),
                      SizedBox(height: 8),
                      Expanded(
                        child: Text(
                          card.description,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.black87,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _HelpCardData {
  final IconData icon;
  final String title;
  final String description;
  final Color color;

  const _HelpCardData({
    required this.icon,
    required this.title,
    required this.description,
    required this.color,
  });
}

// É‰cran de création de story
class CreateStoryScreen extends StatefulWidget {
  final String imagePath;
  final bool isVideo;

  const CreateStoryScreen({
    super.key,
    required this.imagePath,
    required this.isVideo,
  });

  @override
  State<CreateStoryScreen> createState() => _CreateStoryScreenState();
}

class _CreateStoryScreenState extends State<CreateStoryScreen> {
  bool _isLoading = false;
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      _initializeVideo();
    }
  }

  Future<void> _initializeVideo() async {
    _videoController = VideoPlayerController.file(File(widget.imagePath));
    try {
      await _videoController!.initialize();
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
        });
        _videoController!.setLooping(true);
        _videoController!.play();
      }
    } catch (e) {
      debugPrint('Erreur initialization vidéo: $e');
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _publishStory() async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
    });

    debugPrint('[STORY] Début de la publication de la story...');
    debugPrint('[STORY] Type de média: ${widget.isVideo ? "video" : "image"}');
    debugPrint('[STORY] Chemin du fichier: ${widget.imagePath}');

    try {
      final mediaType = widget.isVideo ? 'video' : 'image';

      debugPrint('[STORY] Appel de UserService.createStory...');

      final story = await UserService.createStory(
        filePath: widget.imagePath,
        mediaType: mediaType,
      );

      debugPrint('[STORY] Résultat de la création: $story');

      if (mounted) {
        if (story != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Story publiée avec succès !'),
              backgroundColor: Colors.green,
            ),
          );
          debugPrint('[STORY] Story publiée avec succès!');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Erreur lors de la publication de la story'),
              backgroundColor: Colors.red,
            ),
          );
          debugPrint('[STORY] Erreur: story retournée est null');
        }
        Navigator.pop(context);
      }
    } catch (e, stackTrace) {
      debugPrint('[STORY] Erreur lors de la publication: $e');
      debugPrint('[STORY] Stack trace: $stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de la publication: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          icon: Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Nouvelle Story', style: TextStyle(color: Colors.white)),
        actions: [
          Padding(
            padding: EdgeInsets.only(right: 8),
            child: ElevatedButton(
              onPressed: _isLoading ? null : _publishStory,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: _isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text('Publier'),
            ),
          ),
        ],
      ),
      body: Center(
        child: widget.isVideo ? _buildVideoPreview() : _buildImagePreview(),
      ),
    );
  }

  Widget _buildImagePreview() {
    return Container(
      margin: EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.file(
          File(widget.imagePath),
          fit: BoxFit.contain,
          cacheWidth: 1080,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.grey[900],
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.error, color: Colors.white, size: 48),
                    SizedBox(height: 16),
                    Text(
                      'Erreur de chargement de l\'image',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildVideoPreview() {
    if (!_isVideoInitialized || _videoController == null) {
      return Container(
        color: Colors.grey[900],
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 16),
              Text(
                'Chargement de la vidéo...',
                style: TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: _videoController!.value.aspectRatio,
          child: VideoPlayer(_videoController!),
        ),
      ),
    );
  }
}

class PublicProfileScreen extends StatefulWidget {
  final UserSummary user;
  final bool hasMatch;
  final String? interest;

  const PublicProfileScreen({
    super.key,
    required this.user,
    this.hasMatch = false,
    this.interest,
  });

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen>
    with SingleTickerProviderStateMixin {
  bool _loadingPosts = true;

  List<PostItem> _posts = [];

  bool _hideInvite = false;
  bool _isAlreadyFriend = false;
  String? _matchStatus;
  String? _userInterest;
  bool _loadingInterest = true;

  // Variables pour le système de template de personnalité
  Map<String, dynamic>? _personalityTemplate;
  Questionnaire? _profileQuestionnaire;
  List<Map<String, dynamic>> _profileAnswers = [];
  List<String> _renderedPersonalityLines = [];
  bool _loadingPersonalityData = false;

  late AnimationController _controller;

  late Animation<double> _fadeAnimation;

  late Animation<double> _slideAnimation;

  @override
  void initState() {
    super.initState();

    _loadPosts();

    _loadInviteStatus();

    _loadUserInterest();

    _loadPersonalityTemplateData();

    _controller = AnimationController(
      vsync: this,

      duration: Duration(milliseconds: 800),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,

        curve: Interval(0.0, 0.5, curve: Curves.easeOut),
      ),
    );

    _slideAnimation = Tween<double>(begin: 50.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,

        curve: Interval(0.2, 0.8, curve: Curves.easeOut),
      ),
    );

    _controller.forward();
  }

  // Méthode publique pour recharger le statut d'invitation depuis l'extérieur
  Future<void> refreshInviteStatus() async {
    await _loadInviteStatus();
  }

  Future<void> _loadInviteStatus() async {
    try {
      final meId = await ApiService.getUserId();

      if (meId == null) return;

      final responses = await Future.wait<dynamic>([
        UserService.getInvitations(),
        UserService.getFriends(),
      ]);
      final inv = responses[0] as Map<String, dynamic>;
      final friends = responses[1] as List<Friend>;

      final received = (inv['received'] as List<Invitation>);

      final sent = (inv['sent'] as List<Invitation>);

      final hasAccepted = [...received, ...sent].any((i) {
        final fromId = i.fromUser.id;

        final toId = i.toUser.id;

        final isBetween =
            (fromId == meId && toId == widget.user.id) ||
            (fromId == widget.user.id && toId == meId);

        return isBetween && i.status.toLowerCase() == 'accepted';
      });
      final pendingInvitation = [...received, ...sent].where((i) {
        final fromId = i.fromUser.id;
        final toId = i.toUser.id;
        final isBetween =
            (fromId == meId && toId == widget.user.id) ||
            (fromId == widget.user.id && toId == meId);
        return isBetween && i.status.toLowerCase() == 'pending';
      }).toList();
      final isAlreadyFriend = friends.any((f) => f.id == widget.user.id);

      if (!mounted) return;

      setState(() {
        _isAlreadyFriend = isAlreadyFriend;
        if (hasAccepted || isAlreadyFriend) {
          // Le match a été accepté - masquer le bouton Matcher
          _matchStatus = 'accepted';
          _hideInvite = true;
        } else if (pendingInvitation.isNotEmpty) {
          // En attente - afficher le bouton Annuler
          _matchStatus = 'pending';
          _hideInvite = false;
        } else {
          // Pour tout autre statut (canceled, rejected) ou pas d'invitation,
          // afficher le bouton Matcher pour permettre de retenter
          _matchStatus = null;
          _hideInvite = false;
        }
      });
    } catch (_) {
      // Ignore errors; keep invite visible by default
    }
  }

  // Charger la personnalité de l'utilisateur depuis l'API
  Future<void> _loadUserInterest() async {
    try {
      // Priorité maximale: Vérifier d'abord si on a le texte Gemini dans l'objet user
      if (widget.user.geminiPersonalityText != null &&
          widget.user.geminiPersonalityText!.isNotEmpty) {
        final clean = _sanitizePublicPersonalityText(
          widget.user.geminiPersonalityText,
        );
        if (clean != null) {
          if (mounted) {
            setState(() {
              _userInterest = clean;
              _loadingInterest = false;
            });
          }
          return;
        }
      }

      // Priorité 1: Charger depuis Firestore (les données de personnalité y sont stockées)
      debugPrint(
        '[PublicProfile] Chargement personnalité depuis Firestore pour userId: ${widget.user.id}',
      );
      var firestoreProfile = await FirestoreSocialService.getUserProfileById(
        widget.user.id,
      );

      // Priorité 0: Chercher d'abord le personality_text (texte lisible)
      if (firestoreProfile != null && mounted) {
        // ORDRE CORRIGÉ‰: Les clés Gemini en premier pour prioriser le texte généré par l'IA
        final personalityTextKeys = [
          'personality_gemini',
          'gemini_personality',
          'gemini_personality_text',
          'personality_text',
          'personnalite',
          'personality',
        ];
        for (final key in personalityTextKeys) {
          if (firestoreProfile!.containsKey(key)) {
            final textValue = firestoreProfile[key]?.toString().trim();
            final clean = _sanitizePublicPersonalityText(textValue);
            if (clean != null && clean.isNotEmpty && clean.length > 10) {
              debugPrint(
                '[PublicProfile] Personality text trouvé: ${clean.substring(0, clean.length > 50 ? 50 : clean.length)}...',
              );
              setState(() {
                _userInterest = clean;
                _loadingInterest = false;
              });
              return;
            }
          }
        }

        // Priorité 1: Chercher interest simple
        final interestKeys = ['interest', 'interests'];
        for (final key in interestKeys) {
          if (firestoreProfile!.containsKey(key)) {
            final textValue = firestoreProfile[key]?.toString().trim();
            final clean = _sanitizePublicPersonalityText(textValue);
            if (clean != null && clean.isNotEmpty) {
              debugPrint('[PublicProfile] Interest trouvé: $clean');
              setState(() {
                _userInterest = clean;
                _loadingInterest = false;
              });
              return;
            }
          }
        }

        // On ne retombe plus sur career/religion ici: texte narratif uniquement.
      }

      // Si pas de personality_text, charger les réponses brutes
      debugPrint(
        '[PublicProfile] Pas de personality_text, chargement des réponses brutes',
      );
      try {
        final profileAnswers =
            await FirestoreSocialService.getUserProfileAnswers(widget.user.id);
        if (profileAnswers.isNotEmpty && mounted) {
          debugPrint(
            '[PublicProfile] ${profileAnswers.length} réponses de personnalité trouvées',
          );

          Questionnaire? questionnaire;
          try {
            questionnaire = await UserService.getProfileQuestionnaire();
          } catch (_) {
            questionnaire = null;
          }

          final personalityText = _buildNarrativeParagraphFromAnswers(
            profileAnswers,
            questionnaire,
          );
          if (personalityText.isNotEmpty) {
            debugPrint(
              '[PublicProfile] Personnalité formatée: ${personalityText.substring(0, personalityText.length > 100 ? 100 : personalityText.length)}...',
            );
            setState(() {
              _userInterest = personalityText;
              _loadingInterest = false;
            });
            return;
          }
        }
      } catch (e) {
        debugPrint(
          '[PublicProfile] Erreur chargement réponses questionnaire: $e',
        );
      }

      // Sinon utiliser le profil firestore pour les autres champs
      if (firestoreProfile != null && mounted) {
        debugPrint(
          '[PublicProfile] Profil Firestore trouvé, clés: ${firestoreProfile.keys.toList()}',
        );

        String? interest;
        // Chercher d'abord les champs de personnalité (texte de réponses au questionnaire)
        final personalityKeys = [
          'personality_text',
          'personnalite',
          'personality',
          'profil_text',
          'description',
        ];
        for (final key in personalityKeys) {
          if (firestoreProfile.containsKey(key)) {
            final value = firestoreProfile[key];
            final clean = _sanitizePublicPersonalityText(value?.toString());
            if (clean != null && clean.isNotEmpty) {
              interest = clean;
              debugPrint(
                '[PublicProfile] Personnalité textuelle trouvé dans Firestore: $interest',
              );
              break;
            }
          }
        }

        // Si pas de personnalité textuelle, chercher interest simple
        if (interest == null || interest.isEmpty) {
          final interestKeys = ['interest', 'interests'];
          for (final key in interestKeys) {
            if (firestoreProfile.containsKey(key)) {
              final value = firestoreProfile[key];
              final clean = _sanitizePublicPersonalityText(value?.toString());
              if (clean != null && clean.isNotEmpty) {
                interest = clean;
                debugPrint(
                  '[PublicProfile] Interest trouvé dans Firestore: $interest',
                );
                break;
              }
            }
          }
        }

        // Pas de fallback career/religion ici: personnalité uniquement.

        if (interest != null && interest.isNotEmpty) {
          if (mounted) {
            setState(() {
              _userInterest = interest;
              _loadingInterest = false;
            });
          }
          return;
        }
      } else {
        debugPrint('[PublicProfile] Profil Firestore null ou vide');
      }

      // Priorité 2: Essayer avec l'API Django si Firestore n'a pas les données
      debugPrint('[PublicProfile] Fallback: Chargement depuis l\'API Django');
      final userProfile = await UserService.getUserProfile(widget.user.id);
      if (userProfile != null && mounted) {
        debugPrint(
          '[PublicProfile] Profil API trouvé, clés: ${userProfile.keys.toList()}',
        );

        String? interest;

        // Chercher d'abord les champs de personnalité
        final personalityKeys = [
          'personality',
          'personnalite',
          'personality_text',
          'description',
        ];
        for (final key in personalityKeys) {
          if (userProfile.containsKey(key)) {
            final value = userProfile[key];
            final clean = _sanitizePublicPersonalityText(value?.toString());
            if (clean != null && clean.isNotEmpty) {
              interest = clean;
              debugPrint(
                '[PublicProfile] Personnalité trouvé dans API: $interest',
              );
              break;
            }
          }
        }

        // Sinon chercher interest
        if (interest == null || interest.isEmpty) {
          final interestKeys = [
            'interest',
            'center_of_interest',
            'centre_of_interest',
            'interests',
          ];
          for (final key in interestKeys) {
            if (userProfile.containsKey(key)) {
              final value = userProfile[key];
              final clean = _sanitizePublicPersonalityText(value?.toString());
              if (clean != null && clean.isNotEmpty) {
                interest = clean;
                debugPrint(
                  '[PublicProfile] Interest trouvé dans API: $interest',
                );
                break;
              }
            }
          }
        }
        setState(() {
          _userInterest = interest;
          _loadingInterest = false;
        });
      } else {
        if (mounted) {
          setState(() {
            _loadingInterest = false;
          });
        }
      }
    } catch (e) {
      debugPrint('[PublicProfile] Erreur chargement intérêt: $e');
      if (mounted) {
        setState(() {
          _loadingInterest = false;
        });
      }
    }
  }

  // Méthode pour charger les données du template de personnalité
  Future<void> _loadPersonalityTemplateData() async {
    if (!mounted) return;

    try {
      setState(() {
        _loadingPersonalityData = true;
      });

      // Charger le template
      Map<String, dynamic> template = {};
      try {
        template = await UserService.getPersonalityTemplate();
      } catch (_) {
        template = {};
      }

      // Charger le questionnaire
      Questionnaire? questionnaire;
      try {
        questionnaire = await UserService.getProfileQuestionnaire();
      } catch (_) {
        questionnaire = null;
      }

      // Charger les réponses de l'utilisateur
      List<Map<String, dynamic>> answers = [];
      try {
        answers = await FirestoreSocialService.getUserProfileAnswers(
          widget.user.id,
        );
      } catch (_) {
        answers = [];
      }

      if (!mounted) return;

      // Générer les lignes rendues
      final answersByNumber = _answersByQuestionNumber(
        questionnaire: questionnaire,
        answers: answers,
      );

      final configuredLines = ((template['lines'] as List?) ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final renderedLines = _renderTemplateLines(
        lines: configuredLines,
        answersByNumber: answersByNumber,
      );

      setState(() {
        _personalityTemplate = template;
        _profileQuestionnaire = questionnaire;
        _profileAnswers = answers;
        _renderedPersonalityLines = renderedLines;
        _loadingPersonalityData = false;
      });
    } catch (e) {
      debugPrint('[PublicProfile] Erreur chargement template personnalité: $e');
      if (mounted) {
        setState(() {
          _loadingPersonalityData = false;
        });
      }
    }
  }

  /// Vérifie si une chaîne ressemble É  un ID (et non É  du texte lisible)
  bool _isLikelyId(String text) {
    if (text.isEmpty) return false;

    // IDs Firestore: formes comme 'Ahk123...', 'xyz123...', etc.
    // IDs numériques: purement des chiffres
    // IDs alphanumériques courts: moins de 10 caractères, mélange de lettres et chiffres

    // Si c'est purement numérique et long (> 6 chiffres), c'est probablement un ID
    if (RegExp(r'^\d{6,}$').hasMatch(text)) {
      return true;
    }

    // Si c'est un mélange de lettres et chiffres, courts (< 15 caractères)
    // et ne contient pas d'espaces (pas une phrase)
    if (text.length < 15 &&
        RegExp(r'^[a-zA-Z0-9]+$').hasMatch(text) &&
        !text.contains(' ')) {
      // Vérifier si ça ressemble à un hash Firestore (commence par une lettre majuscule ou minuscule)
      if (RegExp(r'^[a-zA-Z][a-zA-Z0-9]{5,}$').hasMatch(text)) {
        return true;
      }
    }

    return false;
  }

  /// Résout le texte de la réponse en utilisant le questionnaire
  String _resolveAnswerTextWithQuestionnaire(
    Map<String, dynamic> answer,
    Questionnaire? questionnaire,
  ) {
    final answerText = answer['answer_text']?.toString().trim() ?? '';
    final choiceId = answer['choice']?.toString().trim() ?? '';
    final questionId = (answer['question'] ?? '').toString().trim();

    // Si answer_text est disponible et n'est pas un ID, l'utiliser
    if (answerText.isNotEmpty && !_isLikelyId(answerText)) {
      return answerText;
    }

    // Si choiceId est disponible, essayer de résoudre via le questionnaire
    if (choiceId.isNotEmpty && questionnaire != null) {
      final questionsById = <String, Question>{};
      for (final q in questionnaire.questions ?? []) {
        questionsById[q.id] = q;
      }

      final question = questionsById[questionId];
      if (question != null) {
        for (final choice in question.choices ?? []) {
          if (choice.id == choiceId) {
            return choice.text.trim();
          }
        }
      }

      // Si on n'a pas trouvé dans le questionnaire et que choiceId n'est pas un ID, l'utiliser
      if (!_isLikelyId(choiceId)) {
        return choiceId;
      }
    }

    // Dernier recours: retourner l'answer_text tel quel
    return answerText.isNotEmpty ? answerText : choiceId;
  }

  Map<int, String> _answersByQuestionNumber({
    required Questionnaire? questionnaire,
    required List<Map<String, dynamic>> answers,
  }) {
    if (answers.isEmpty) return const {};

    final questions = [...(questionnaire?.questions ?? const <Question>[])];

    final questionToNumber = <String, int>{};
    for (int i = 0; i < questions.length; i++) {
      questionToNumber[questions[i].id] = i + 1;
    }

    final questionById = <String, Question>{for (final q in questions) q.id: q};

    final result = <int, String>{};
    for (final answer in answers) {
      final qid = (answer['question'] ?? '').toString().trim();
      if (qid.isEmpty) continue;
      final number = questionToNumber[qid];
      if (number == null) continue;
      final resolved = _resolveAnswerTextWithQuestionnaire(
        answer,
        questionnaire,
      );
      if (resolved.isEmpty || _isLikelyId(resolved)) continue;
      result[number] = resolved;
    }

    return result;
  }

  List<String> _renderTemplateLines({
    required List<String> lines,
    required Map<int, String> answersByNumber,
  }) {
    if (lines.isEmpty) return const [];
    final out = <String>[];
    final markerRegex = RegExp(r'\((\d+)\)');

    for (final rawLine in lines) {
      final rendered = rawLine.replaceAllMapped(markerRegex, (match) {
        final number = int.tryParse(match.group(1) ?? '');
        if (number == null) return match.group(0) ?? '';
        final value = answersByNumber[number];
        if (value == null || value.trim().isEmpty) {
          return '...';
        }
        return value.trim();
      });
      if (rendered.trim().isNotEmpty) {
        out.add(rendered.trim());
      }
    }

    return out;
  }

  String _buildNarrativeParagraphFromAnswers(
    List<Map<String, dynamic>> answers,
    Questionnaire? questionnaire,
  ) {
    if (answers.isEmpty || questionnaire == null) return '';

    final displayName = '${widget.user.firstName} ${widget.user.lastName}'
        .trim();
    final paragraph = GeminiService.generateFallbackPersonalityText(
      questionnaire: questionnaire,
      answers: answers,
      userName: displayName.isEmpty ? null : displayName,
      gender: widget.user.gender,
    );
    return paragraph.trim();
  }

  Future<void> _sendMatchRequest() async {
    // Vérifier si l'utilisateur a complété son questionnaire
    var profileCompleted = false;

    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        profileCompleted = (data['profile_completed'] ?? false) == true;
      }

      // Fallback robuste: si des réponses existent déjÉ  en base, on considère
      // le profil questionnaire comme complété
      if (!profileCompleted) {
        final answers = await UserService.getProfileAnswers();
        profileCompleted = answers.any((a) {
          final choice = (a['choice'] ?? '').toString().trim();
          final answerText = (a['answer_text'] ?? '').toString().trim();
          return choice.isNotEmpty || answerText.isNotEmpty;
        });
      }
    } catch (e) {
      // En cas d'erreur, on autorise l'envoi
      profileCompleted = true;
    }

    // Vérifier si l'utilisateur a complété son questionnaire
    if (!profileCompleted) {
      if (!mounted) return;

      final shouldFill = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Questionnaire requis',
            style: TextStyle(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'Veuillez remplir votre questionnaire avant de pouvoir faire un match avec un utilisateur.',
            style: TextStyle(fontSize: 15),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Annuler', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text('Remplir le questionnaire'),
            ),
          ],
        ),
      );

      if (shouldFill == true) {
        if (!mounted) return;
        Navigator.pushNamed(context, '/user-questions');
      }
      return;
    }

    // Si le questionnaire est complété, envoyer l'invitation
    try {
      await UserService.sendInvitation(widget.user.id);

      if (!mounted) return;

      setState(() {
        _matchStatus = 'pending';
        _hideInvite = true;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Match love envoyé à ${widget.user.firstName} ??'),

          backgroundColor: Colors.green,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    }
  }

  // Méthode pour afficher la section de personnalité si l'utilisateur a fait un lovecheck
  Widget _buildPersonalitySection() {
    final user = widget.user;
    final displayName = '${user.firstName} ${user.lastName}'.trim();
    final firstName = displayName.split(' ').first;

    // Vérifier si on a des lignes rendues depuis le template
    // Utiliser l'intérêt chargé depuis l'API, avec fallback sur l'intérêt local
    final interest = _userInterest ?? user.interest;
    final hasInterest = interest != null && interest.isNotEmpty;
    final hasContent = hasInterest;

    return Container(
      margin: EdgeInsets.all(16),
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primary.withOpacity(0.1),
            AppColors.primary.withOpacity(0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primary.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.psychology_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Profil de Personnalite',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _loadingInterest
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Chargement du profil...',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  )
                : hasContent
                ? SingleChildScrollView(
                    child: Text(
                      _parseInterestText(interest ?? ''),
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.black87,
                        height: 1.5,
                      ),
                      softWrap: true,
                    ),
                  )
                : Column(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 48,
                        color: Colors.grey[400],
                      ),
                      SizedBox(height: 12),
                      Text(
                        '$firstName n\'a pas encore complété son profil de personnalité.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.grey[600],
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
          ),
          SizedBox(height: 12),
          // Masquer le badge de statut pendant le chargement
          if (!_loadingInterest)
            Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: hasContent
                      ? Colors.green.withOpacity(0.1)
                      : Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: hasContent
                        ? Colors.green.withOpacity(0.3)
                        : Colors.orange.withOpacity(0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasContent
                          ? Icons.check_circle_rounded
                          : Icons.pending_outlined,
                      color: hasContent ? Colors.green : Colors.orange,
                      size: 16,
                    ),
                    SizedBox(width: 6),
                    Text(
                      hasContent ? 'Profil complet' : 'Profil en attente',
                      style: TextStyle(
                        fontSize: 13,
                        color: hasContent
                            ? Colors.green.shade700
                            : Colors.orange.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _looksLikeQaOrRawTemplateText(String text) {
    final lower = text.toLowerCase();
    return lower.contains('question:') ||
        lower.contains('réponse:') ||
        lower.contains('reponse:') ||
        lower.contains('vous avez répondu') ||
        lower.contains('vous avez repondu') ||
        lower.contains('dans le questionnaire') ||
        lower.contains('selon ses réponses') ||
        lower.contains('selon ses reponses');
  }

  bool _looksLikeIdPayload(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;

    // Cas fréquent observé: "p2D1gCu..._c2; 9ynjg..._c2; ..."
    final tokenPattern = RegExp(r'^[A-Za-z0-9]{8,}_[A-Za-z0-9]{2,}$');
    final parts = trimmed
        .split(RegExp(r'[;\n,]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (parts.isNotEmpty && parts.every((p) => tokenPattern.hasMatch(p))) {
      return true;
    }

    // IDs de choix du type "..._c2"
    if (RegExp(r'\b[A-Za-z0-9]{8,}_c\d+\b').hasMatch(trimmed)) {
      return true;
    }

    return false;
  }

  String _fixMojibake(String text) {
    var out = text;
    final replacements = <String, String>{
      'é': 'é',
      'è': 'è',
      'ê': 'ê',
      'ë': 'ë',
      'à': 'à',
      'â': 'â',
      'î': 'î',
      'ô': 'ô',
      'ù': 'ù',
      'û': 'û',
      'ç': 'ç',
      'â€™': "'",
      'â€œ': '"',
      'â€': '"',
      'â€“': '-',
      'â€¢': '•',
    };
    replacements.forEach((bad, good) {
      out = out.replaceAll(bad, good);
    });
    return out;
  }

  String? _sanitizePublicPersonalityText(String? raw) {
    if (raw == null) return null;
    final text = _fixMojibake(raw).trim();
    if (text.isEmpty) return null;
    if (_looksLikeIdPayload(text)) return null;
    if (_looksLikeQaOrRawTemplateText(text)) return null;
    final lower = text.toLowerCase();
    if (lower.contains('carrière:') ||
        lower.contains('carriere:') ||
        lower.contains('religion:') ||
        lower.contains('ethnie:') ||
        lower.contains('village:')) {
      return null;
    }
    return _parseInterestText(text);
  }

  String _parseInterestText(String interest) {
    if (interest.trim().isEmpty) return interest;
    var text = _fixMojibake(interest);
    text = text.replaceAll('•', ' ');
    text = text.replaceAll('â€¢', ' ');
    text = text.replaceAll('\r\n', '\n');
    text = text.replaceAll('\n\n', '. ');
    text = text.replaceAll('\n', ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text;
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  Future<void> _loadPosts() async {
    setState(() => _loadingPosts = true);

    try {
      final posts = await UserService.getPosts(userId: widget.user.id);

      if (mounted) {
        setState(() {
          _posts = posts;

          _loadingPosts = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingPosts = false);
      }
    }
  }

  String? _resolveAvatarUrl(String? url) {
    if (url == null || url.isEmpty) return null;

    if (url.startsWith('http://') || url.startsWith('https://')) return url;

    var rel = url;

    if (rel.startsWith('/media/')) {
      rel = rel.substring('/media/'.length);
    } else if (rel.startsWith('media/')) {
      rel = rel.substring('media/'.length);
    } else if (rel.startsWith('/')) {
      rel = rel.substring(1);
    }

    return Endpoints.mediaProxy(rel);
  }

  Widget _buildUserAvatar(UserSummary user) {
    final name = '${user.firstName} ${user.lastName}'.trim();

    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    final url = _resolveAvatarUrl(user.profileImageUrl);

    return Container(
      width: 40,

      height: 40,

      decoration: BoxDecoration(
        shape: BoxShape.circle,

        gradient: LinearGradient(
          begin: Alignment.topCenter,

          end: Alignment.bottomCenter,

          colors: [AppColors.bg, AppColors.bgLight],
        ),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.3),

            blurRadius: 8,

            offset: Offset(0, 3),
          ),
        ],
      ),

      child: ClipOval(
        child: url != null
            ? Image.network(url, fit: BoxFit.cover)
            : Center(
                child: Text(
                  initial,

                  style: TextStyle(
                    fontSize: 16,

                    fontWeight: FontWeight.bold,

                    color: AppColors.primaryDark,
                  ),
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.user.firstName} ${widget.user.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    final avatarUrl = _resolveAvatarUrl(widget.user.profileImageUrl);
    final coverUrl = _resolveAvatarUrl(widget.user.coverImageUrl);

    return Scaffold(
      body: CustomScrollView(
        physics: BouncingScrollPhysics(),

        slivers: [
          SliverAppBar(
            expandedHeight: 300,

            pinned: true,

            backgroundColor: Colors.transparent,

            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,

                    end: Alignment.bottomCenter,

                    colors: [
                      AppColors.primary,

                      AppColors.primaryDark.withOpacity(0.8),

                      AppColors.primaryDarker.withOpacity(0.6),
                    ],
                  ),
                ),

                child: Stack(
                  children: [
                    if (coverUrl != null)
                      Positioned.fill(
                        child: Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => SizedBox.shrink(),
                        ),
                      ),
                    if (coverUrl != null)
                      Positioned.fill(
                        child: Container(color: Colors.black.withOpacity(0.22)),
                      ),
                    AnimatedBuilder(
                      animation: _controller,

                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(0, _slideAnimation.value),

                          child: Opacity(
                            opacity: _fadeAnimation.value,

                            child: child,
                          ),
                        );
                      },

                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,

                          children: [
                            Container(
                              width: 120,

                              height: 120,

                              decoration: BoxDecoration(
                                shape: BoxShape.circle,

                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,

                                  end: Alignment.bottomCenter,

                                  colors: [Colors.white, AppColors.bg],
                                ),

                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withOpacity(0.5),

                                    blurRadius: 30,

                                    spreadRadius: 5,
                                  ),
                                ],

                                border: Border.all(
                                  color: Colors.white,

                                  width: 4,
                                ),
                              ),

                              child: ClipOval(
                                child: avatarUrl != null
                                    ? Image.network(
                                        avatarUrl,

                                        fit: BoxFit.cover,
                                      )
                                    : Center(
                                        child: Text(
                                          initial,

                                          style: TextStyle(
                                            fontSize: 48,

                                            fontWeight: FontWeight.bold,

                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                              ),
                            ),

                            SizedBox(height: 20),

                            Text(
                              name.isNotEmpty ? name : 'Utilisateur',

                              style: TextStyle(
                                fontSize: 28,

                                fontWeight: FontWeight.bold,

                                color: Colors.white,

                                shadows: [
                                  Shadow(
                                    color: Colors.black26,

                                    blurRadius: 10,

                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: AnimatedBuilder(
              animation: _controller,

              builder: (context, child) {
                return Transform.translate(
                  offset: Offset(0, _slideAnimation.value),

                  child: Opacity(opacity: _fadeAnimation.value, child: child),
                );
              },

              child: Container(
                padding: EdgeInsets.all(20),

                child: Column(
                  children: [
                    if (_isAlreadyFriend || _matchStatus == 'accepted')
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.green.withOpacity(0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              color: Colors.green,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Match love accepte',
                              style: TextStyle(
                                color: Colors.green.shade800,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (_matchStatus == 'pending')
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.orange.withOpacity(0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.hourglass_top_rounded,
                              color: Colors.orange,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Match love en attente',
                              style: TextStyle(
                                color: Colors.orange.shade800,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (!_hideInvite &&
                        !_isAlreadyFriend &&
                        _matchStatus != 'pending' &&
                        _matchStatus != 'accepted')
                      ElevatedButton(
                        onPressed: () => _sendMatchRequest(),

                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,

                          foregroundColor: Colors.white,

                          minimumSize: Size(double.infinity, 56),

                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),

                          elevation: 5,

                          shadowColor: AppColors.primary.withOpacity(0.5),
                        ),

                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,

                          children: [
                            Icon(Icons.person_add_alt_1_rounded),

                            SizedBox(width: 12),

                            Text(
                              'Demander un match love',

                              style: TextStyle(
                                fontSize: 16,

                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),

                    SizedBox(height: 16),

                    // Afficher la personnalité de l'utilisateur après le bouton Demander un match love
                    if (widget.hasMatch || true) _buildPersonalitySection(),

                    SizedBox(height: 14),

                    Align(
                      alignment: Alignment.centerLeft,

                      child: Text(
                        'Publications',

                        style: TextStyle(
                          fontSize: 20,

                          fontWeight: FontWeight.bold,

                          color: AppColors.primaryDark,
                        ),
                      ),
                    ),

                    SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),

          _buildPostsGrid(),
        ],
      ),
    );
  }

  Widget _buildPostsGrid() {
    if (_loadingPosts) {
      return SliverToBoxAdapter(
        child: Container(
          height: 200,

          child: Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
        ),
      );
    }

    if (_posts.isEmpty) {
      return SliverToBoxAdapter(
        child: Container(
          padding: EdgeInsets.all(40),

          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.circular(20),

            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withOpacity(0.1),

                blurRadius: 10,

                offset: Offset(0, 5),
              ),
            ],
          ),

          child: Column(
            children: [
              Icon(
                Icons.photo_library_rounded,

                size: 60,

                color: AppColors.primary.withOpacity(0.3),
              ),

              SizedBox(height: 16),

              Text(
                'Aucune publication',

                style: TextStyle(
                  fontSize: 16,

                  fontWeight: FontWeight.w600,

                  color: AppColors.primaryDarker,
                ),
              ),

              SizedBox(height: 8),

              Text(
                'Cet utilisateur n\'a pas encore publié de contenu',

                textAlign: TextAlign.center,

                style: TextStyle(color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,

        crossAxisSpacing: 2,

        mainAxisSpacing: 2,

        childAspectRatio: 1,
      ),

      delegate: SliverChildBuilderDelegate((context, index) {
        return _buildPostGridTile(_posts[index]);
      }, childCount: _posts.length),
    );
  }

  Widget _buildPostGridTile(PostItem post) {
    final mediaUrl = post.mediaUrl.isEmpty
        ? null
        : _resolveAvatarUrl(post.mediaUrl);

    final isVideo = post.mediaType == 'video';

    return GestureDetector(
      onTap: () => _openPostDetail(post),

      child: Hero(
        tag: 'post-${post.id}',

        child: Container(
          decoration: BoxDecoration(color: Colors.grey[200]),

          child: Stack(
            fit: StackFit.expand,

            children: [
              if (mediaUrl != null && !isVideo)
                Image.network(
                  mediaUrl,

                  fit: BoxFit.cover,

                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;

                    final total = loadingProgress.expectedTotalBytes;

                    final progress = total == null
                        ? null
                        : loadingProgress.cumulativeBytesLoaded / total;

                    return Center(
                      child: CircularProgressIndicator(
                        value: progress,

                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppColors.primary,
                        ),
                      ),
                    );
                  },
                ),

              if (isVideo)
                Center(
                  child: Icon(
                    Icons.play_circle_fill_rounded,

                    color: Colors.white,

                    size: 40,
                  ),
                ),

              Positioned(
                bottom: 0,

                left: 0,

                right: 0,

                child: Container(
                  height: 30,

                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,

                      end: Alignment.topCenter,

                      colors: [
                        Colors.black.withOpacity(0.5),

                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPostDetail(PostItem post) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _PostDetailScreen(post: post)),
    );
  }

  Widget _buildPostDetail(PostItem post) {
    final mediaUrl = post.mediaUrl.isEmpty
        ? null
        : _resolveAvatarUrl(post.mediaUrl);

    final isVideo = post.mediaType == 'video';

    return SingleChildScrollView(
      controller: ScrollController(),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Container(
            width: 60,

            height: 5,

            margin: EdgeInsets.symmetric(vertical: 12),

            decoration: BoxDecoration(
              color: Colors.grey[300],

              borderRadius: BorderRadius.circular(10),
            ),
          ),

          if (mediaUrl != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(15),

              child: isVideo
                  ? _VideoPlayerTile(url: mediaUrl)
                  : Image.network(
                      mediaUrl,
                      fit: BoxFit.cover,
                      width: double.infinity,
                    ),
            ),

          Padding(
            padding: EdgeInsets.all(16),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                if (post.caption.isNotEmpty)
                  Text(
                    post.caption,

                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                  ),

                SizedBox(height: 16),

                Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        post.liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,

                        color: AppColors.primary,
                      ),

                      onPressed: () async {
                        await UserService.toggleLike(post.id);

                        await _loadPosts();
                      },
                    ),

                    GestureDetector(
                      onTap: () => _openLikes(post.id),

                      child: Text(
                        '${post.likesCount}',

                        style: TextStyle(
                          fontSize: 16,

                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                    SizedBox(width: 20),

                    IconButton(
                      icon: Icon(Icons.comment_rounded, color: Colors.grey),

                      onPressed: () => _openComments(post),
                    ),

                    Text(
                      '${post.commentsCount}',

                      style: TextStyle(
                        fontSize: 16,

                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openComments(PostItem post) async {
    final controller = TextEditingController();

    final comments = await UserService.getComments(post.id);

    if (!mounted) return;

    showModalBottomSheet(
      context: context,

      isScrollControlled: true,

      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,

            right: 16,

            top: 16,

            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),

          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: [
              Text(
                'Commentaires',

                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),

              SizedBox(height: 16),

              Expanded(
                child: ListView.builder(
                  itemCount: comments.length,

                  itemBuilder: (context, index) {
                    final c = comments[index];

                    final name = '${c.user.firstName} ${c.user.lastName}'
                        .trim();

                    return Container(
                      margin: EdgeInsets.only(bottom: 12),

                      padding: EdgeInsets.all(12),

                      decoration: BoxDecoration(
                        color: Colors.grey[100],

                        borderRadius: BorderRadius.circular(15),
                      ),

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Text(
                            name.isNotEmpty ? name : 'Utilisateur',

                            style: TextStyle(
                              fontWeight: FontWeight.bold,

                              color: Color(0xFF4A148C),
                            ),
                          ),

                          SizedBox(height: 4),

                          Text(c.text),
                        ],
                      ),
                    );
                  },
                ),
              ),

              SizedBox(height: 16),

              TextField(
                controller: controller,

                decoration: InputDecoration(
                  hintText: 'Ajouter un commentaire...',

                  filled: true,

                  fillColor: Colors.grey[100],

                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(25),

                    borderSide: BorderSide.none,
                  ),

                  suffixIcon: IconButton(
                    icon: Icon(Icons.send_rounded, color: AppColors.primary),

                    onPressed: () async {
                      await UserService.addComment(
                        post.id,
                        controller.text.trim(),
                      );

                      if (!context.mounted) return;

                      Navigator.pop(context);

                      await _loadPosts();
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openLikes(int postId) async {
    final likes = await UserService.getPostLikes(postId);

    if (!mounted) return;

    showModalBottomSheet(
      context: context,

      builder: (context) {
        return Container(
          padding: EdgeInsets.all(16),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Text(
                'Personnes qui aiment cette publication',

                style: TextStyle(
                  fontSize: 18,

                  fontWeight: FontWeight.bold,

                  color: AppColors.primaryDark,
                ),
              ),

              SizedBox(height: 16), //16

              Expanded(
                child: ListView.builder(
                  itemCount: likes.length,

                  itemBuilder: (context, index) {
                    final u = likes[index];

                    final name = '${u.firstName} ${u.lastName}'.trim();

                    return ListTile(
                      leading: _buildUserAvatar(u),

                      title: Text(name.isNotEmpty ? name : 'Utilisateur'),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PostDetailScreen extends StatefulWidget {
  final PostItem post;

  const _PostDetailScreen({required this.post});

  @override
  State<_PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<_PostDetailScreen> {
  late bool _liked;
  late int _likesCount;
  late int _commentsCount;
  bool _loadingComments = true;
  bool _sendingComment = false;
  int? _myUserId;
  List<PostComment> _comments = [];
  final TextEditingController _commentController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _liked = widget.post.liked;
    _likesCount = widget.post.likesCount;
    _commentsCount = widget.post.commentsCount;
    ApiService.getUserId().then((id) {
      if (!mounted) return;
      setState(() => _myUserId = id);
    });
    _loadComments();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  String? _resolveUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    final rel = url.startsWith('/') ? url.substring(1) : url;
    return Endpoints.mediaProxy(rel);
  }

  String _formatTime(String value) {
    try {
      final date = DateTime.parse(value).toLocal();
      final hh = date.hour.toString().padLeft(2, '0');
      final mm = date.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    } catch (_) {
      return '';
    }
  }

  Future<void> _loadComments() async {
    try {
      final comments = await UserService.getComments(widget.post.id);
      if (!mounted) return;
      setState(() {
        _comments = comments;
        _loadingComments = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingComments = false);
    }
  }

  Future<void> _toggleLike() async {
    final nextLiked = !_liked;
    setState(() {
      _liked = nextLiked;
      _likesCount += nextLiked ? 1 : -1;
      if (_likesCount < 0) _likesCount = 0;
    });
    try {
      await UserService.toggleLike(widget.post.id);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _liked = !nextLiked;
        _likesCount += nextLiked ? -1 : 1;
      });
    }
  }

  Future<void> _sendComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _sendingComment) return;
    setState(() => _sendingComment = true);
    try {
      await UserService.addComment(widget.post.id, text);
      _commentController.clear();
      await _loadComments();
      if (!mounted) return;
      setState(() {
        _commentsCount = _comments.length;
        _sendingComment = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendingComment = false);
    }
  }

  bool _isMyComment(PostComment comment) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (myUid != null && myUid.isNotEmpty && comment.uid == myUid) {
      return true;
    }
    return _myUserId != null &&
        comment.userId != null &&
        _myUserId == comment.userId;
  }

  Future<void> _editComment(PostComment comment) async {
    final controller = TextEditingController(text: comment.text);
    final updatedText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Modifier le commentaire'),
        content: TextField(
          controller: controller,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: 'Votre commentaire...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (!mounted || updatedText == null || updatedText.isEmpty) return;
    if (updatedText == comment.text.trim()) return;

    try {
      await UserService.updateComment(
        postId: widget.post.id,
        commentId: comment.id,
        text: updatedText,
      );
      await _loadComments();
      if (!mounted) return;
      setState(() {
        _commentsCount = _comments.length;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Commentaire modifie.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _deleteComment(PostComment comment) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer le commentaire'),
        content: Text('Voulez-vous vraiment supprimer ce commentaire ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await UserService.deleteComment(
        postId: widget.post.id,
        commentId: comment.id,
      );
      await _loadComments();
      if (!mounted) return;
      setState(() {
        _commentsCount = _comments.length;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Commentaire supprime.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _showCommentMenu(PostComment comment) async {
    if (!_isMyComment(comment)) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.edit_rounded),
              title: Text('Modifier'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: Icon(Icons.delete_rounded, color: Colors.red),
              title: Text('Supprimer', style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') {
      await _editComment(comment);
    } else if (action == 'delete') {
      await _deleteComment(comment);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final mediaUrl = _resolveUrl(post.mediaUrl);
    final avatarUrl = _resolveUrl(post.user.profileImageUrl);
    final authorName = '${post.user.firstName} ${post.user.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        title: Text('Publication'),
        toolbarHeight: 86,
        actions: [
          Padding(
            padding: EdgeInsets.only(right: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: Colors.white,
                  backgroundImage: avatarUrl != null
                      ? NetworkImage(avatarUrl)
                      : null,
                  child: avatarUrl == null
                      ? Text(
                          authorName.isNotEmpty
                              ? authorName[0].toUpperCase()
                              : 'U',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
                SizedBox(height: 3),
                SizedBox(
                  width: 88,
                  child: Text(
                    authorName.isNotEmpty ? authorName : 'Utilisateur',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(height: 6),
            Expanded(
              child: Container(
                width: double.infinity,
                color: Colors.black,
                child: mediaUrl == null
                    ? Center(
                        child: Icon(Icons.broken_image, color: Colors.white70),
                      )
                    : post.mediaType == 'video'
                    ? _VideoPlayerTile(url: mediaUrl)
                    : InteractiveViewer(
                        minScale: 1,
                        maxScale: 4,
                        child: Image.network(
                          mediaUrl,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.contain,
                        ),
                      ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _toggleLike,
                    icon: Icon(
                      _liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: _liked ? Colors.red : AppColors.primaryDark,
                    ),
                  ),
                  Text(
                    '$_likesCount',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(width: 14),
                  Icon(Icons.message_outlined, color: Colors.grey[700]),
                  SizedBox(width: 6),
                  Text(
                    '$_commentsCount',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (post.caption.trim().isNotEmpty) ...[
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        post.caption.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: Colors.black87),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              constraints: BoxConstraints(maxHeight: 190),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Colors.grey[200]!)),
              ),
              child: _loadingComments
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : _comments.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        // 'Aucun message pour le moment.',
                        'Aucun commentaire pour le moment.',
                        style: TextStyle(color: Colors.black54),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: _comments.length,
                      itemBuilder: (context, index) {
                        final c = _comments[index];
                        final n = '${c.user.firstName} ${c.user.lastName}'
                            .trim()
                            .replaceAll('-', '')
                            .replaceAll('  ', ' ');
                        return Padding(
                          padding: EdgeInsets.only(bottom: 6),
                          child: GestureDetector(
                            onLongPress: _isMyComment(c)
                                ? () => _showCommentMenu(c)
                                : null,
                            child: RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  color: Colors.black87,
                                  fontSize: 13,
                                ),
                                children: [
                                  TextSpan(
                                    text:
                                        '${n.isNotEmpty ? n : 'Utilisateur'}: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  TextSpan(text: c.text),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      minLines: 1,
                      maxLines: 2,
                      decoration: InputDecoration(
                        // hintText: 'Ecrire un message...',
                        hintText: 'Ecrire un commentaire...',
                        filled: true,
                        fillColor: Colors.grey[100],
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  IconButton(
                    onPressed: _sendingComment ? null : _sendComment,
                    icon: _sendingComment
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.send_rounded, color: AppColors.primary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoPlayerTile extends StatefulWidget {
  final String url;

  _VideoPlayerTile({required this.url});

  @override
  State<_VideoPlayerTile> createState() => _VideoPlayerTileState();
}

class _StoryVideoPlayer extends StatefulWidget {
  final String url;
  final bool isPaused;

  const _StoryVideoPlayer({required this.url, required this.isPaused});

  @override
  State<_StoryVideoPlayer> createState() => _StoryVideoPlayerState();
}

class _StoryVideoPlayerState extends State<_StoryVideoPlayer> {
  late final VideoPlayerController _controller;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {
          _isInitialized = true;
        });
        _controller.setLooping(true);
        if (!widget.isPaused) {
          _controller.play();
        }
      });
  }

  @override
  void didUpdateWidget(covariant _StoryVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isInitialized) return;
    if (widget.isPaused) {
      _controller.pause();
    } else {
      _controller.play();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
        ),
      );
    }

    final size = _controller.value.size;
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: VideoPlayer(_controller),
      ),
    );
  }
}

// Classe pour afficher les stories en plein écran
class _StoryViewerSheet extends StatefulWidget {
  final StoryGroup storyGroup;
  final VoidCallback? onViewed;

  _StoryViewerSheet({required this.storyGroup, this.onViewed});

  @override
  State<_StoryViewerSheet> createState() => _StoryViewerSheetState();
}

class _StoryViewerSheetState extends State<_StoryViewerSheet> {
  late PageController _pageController;
  int _currentIndex = 0;
  bool _isPaused = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = 0;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.storyGroup.user;
    final name = '${user.firstName} ${user.lastName}'.trim();
    final profileUrl = user.profileImageUrl != null
        ? _resolveAvatarUrlForStory(user.profileImageUrl)
        : null;
    final initial = user.firstName.isNotEmpty
        ? user.firstName[0].toUpperCase()
        : 'U';

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Barre de progression
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                // Photo de profil
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primary,
                  backgroundImage: profileUrl != null
                      ? NetworkImage(profileUrl)
                      : null,
                  child: profileUrl == null
                      ? Text(
                          initial,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
                SizedBox(width: 12),
                // Nom d'utilisateur
                Expanded(
                  child: Text(
                    name.isNotEmpty ? name : 'Utilisateur',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                // Bouton fermer
                IconButton(
                  icon: Icon(Icons.close, color: Colors.white),
                  onPressed: () {
                    widget.onViewed?.call();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
          // Indicateurs de progression
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: List.generate(
                widget.storyGroup.stories.length,
                (index) => Expanded(
                  child: Container(
                    height: 2,
                    margin: EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: index <= _currentIndex
                          ? Colors.white
                          : Colors.white.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 8),
          // Contenu de la story
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              onPageChanged: (index) {
                setState(() {
                  _currentIndex = index;
                });
              },
              itemCount: widget.storyGroup.stories.length,
              itemBuilder: (context, index) {
                final story = widget.storyGroup.stories[index];
                return _buildStoryContent(story);
              },
            ),
          ),
        ],
      ),
    );
  }

  String? _resolveAvatarUrlForStory(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    var rel = url;
    if (rel.startsWith('/media/')) {
      rel = rel.substring('/media/'.length);
    } else if (rel.startsWith('media/')) {
      rel = rel.substring('media/'.length);
    } else if (rel.startsWith('/')) {
      rel = rel.substring(1);
    }
    return Endpoints.mediaProxy(rel);
  }

  Widget _buildStoryContent(Story story) {
    final mediaUrl = story.mediaUrl.isNotEmpty
        ? _resolveAvatarUrlForStory(story.mediaUrl)
        : null;

    return GestureDetector(
      onTap: () {
        if (_currentIndex < widget.storyGroup.stories.length - 1) {
          _pageController.nextPage(
            duration: Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        } else {
          widget.onViewed?.call();
          Navigator.pop(context);
        }
      },
      onLongPress: () {
        setState(() {
          _isPaused = true;
        });
      },
      onLongPressEnd: (details) {
        setState(() {
          _isPaused = false;
        });
      },
      child: Container(
        color: Colors.black,
        child: mediaUrl != null
            ? story.mediaType == 'video'
                  ? _buildVideoStory(mediaUrl)
                  : Image.network(
                      mediaUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          _buildPlaceholderStory(),
                    )
            : _buildPlaceholderStory(),
      ),
    );
  }

  Widget _buildVideoStory(String url) {
    return _StoryVideoPlayer(url: url, isPaused: _isPaused);
  }

  Widget _buildPlaceholderStory() {
    return Center(child: Icon(Icons.image, color: Colors.white54, size: 60));
  }
}

class _VideoPlayerTileState extends State<_VideoPlayerTile> {
  late final VideoPlayerController _controller;

  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();

    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (mounted) setState(() {});
      })
      ..addListener(() {
        if (mounted) {
          setState(() {
            _isPlaying = _controller.value.isPlaying;
          });
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.value.isInitialized) {
      return Container(
        height: 300,

        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,

            end: Alignment.bottomCenter,

            colors: [AppColors.bg, AppColors.bgLight],
          ),

          borderRadius: BorderRadius.circular(15),
        ),

        child: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: _controller.value.aspectRatio,

      child: Stack(
        alignment: Alignment.center,

        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(15),

            child: VideoPlayer(_controller),
          ),

          AnimatedOpacity(
            opacity: _isPlaying ? 0.0 : 1.0,

            duration: Duration(milliseconds: 300),

            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.3),

                borderRadius: BorderRadius.circular(15),
              ),

              child: IconButton(
                icon: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 60,
                  color: Colors.white,
                ),

                onPressed: () {
                  setState(() {
                    _controller.play();
                  });
                },
              ),
            ),
          ),

          Positioned(
            bottom: 10,

            left: 10,

            right: 10,

            child: VideoProgressIndicator(
              _controller,

              allowScrubbing: true,

              colors: VideoProgressColors(
                playedColor: AppColors.primary,

                bufferedColor: AppColors.bgLight,

                backgroundColor: Colors.white24,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
