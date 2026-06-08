import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import 'package:image_picker/image_picker.dart';

import 'package:video_player/video_player.dart';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/endpoints.dart';

import '../models/social.dart';
import 'home_screen.dart';

import '../services/auth_service.dart';

import '../services/user_service.dart';

class ChatScreen extends StatefulWidget {
  final VoidCallback? onAddFriendRequested;

  ChatScreen({super.key, this.onAddFriendRequested});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  bool _loading = true;

  List<Friend> _friends = [];
  Map<int, double?> _partnerScores = {};

  String _searchQuery = '';
  late final AnimationController _listEnterController;
  late final Animation<double> _listEnterAnimation;
  final Set<int> _selectedFriendIds = <int>{};
  bool _deletingSelected = false;
  Map<int, int> _unreadByPartner = <int, int>{};
  Map<int, int> _unreadByPartnerLive = <int, int>{};
  Map<int, int> _unreadByPartnerApi = <int, int>{};
  StreamSubscription<Map<int, int>>? _unreadByPartnerSub;
  StreamSubscription<Map<int, int>>? _unreadByPartnerApiSub;
  StreamSubscription<User?>? _authStateSub;
  String? _activeUid;

  @override
  void initState() {
    super.initState();

    _listEnterController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 500),
    );
    _listEnterAnimation = CurvedAnimation(
      parent: _listEnterController,
      curve: Curves.easeOutCubic,
    );
    _listEnterController.forward();

    _loadFriends();
    _bindUnreadByPartner();
    _activeUid = FirebaseAuth.instance.currentUser?.uid;
    _authStateSub = FirebaseAuth.instance.authStateChanges().listen(
      _handleAuthStateChanged,
    );
  }

  @override
  void dispose() {
    _listEnterController.dispose();
    _unreadByPartnerSub?.cancel();
    _unreadByPartnerApiSub?.cancel();
    _authStateSub?.cancel();
    super.dispose();
  }

  Future<void> _loadFriends() async {
    setState(() => _loading = true);

    try {
      final friends = await UserService.getFriends();
      Map<int, double?> partnerScores = {};
      try {
        final matches = await UserService.getMatches();
        for (final match in matches) {
          final partnerId = match.partner.id;
          if (partnerId == 0) continue;
          final otherScore = match.scoreB;
          if (otherScore != null) {
            partnerScores[partnerId] = otherScore;
          }
        }
      } catch (_) {
        partnerScores = {};
      }

      setState(() {
        _friends = friends;
        _partnerScores = partnerScores;
        _selectedFriendIds.removeWhere(
          (id) => !friends.any((friend) => friend.id == id),
        );

        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);

      if (mounted) {
        _showErrorSnackbar('Erreur lors du chargement: $e');
      }
    }
  }

  List<Friend> get _filteredFriends {
    final base = _searchQuery.isEmpty
        ? _friends
        : _friends.where((friend) {
            final name = '${friend.firstName} ${friend.lastName}'.toLowerCase();
            final email = friend.email.toLowerCase();
            return name.contains(_searchQuery.toLowerCase()) ||
                email.contains(_searchQuery.toLowerCase());
          }).toList();

    final list = base.toList();
    list.sort((a, b) {
      final unreadA = _unreadByPartner[a.id] ?? 0;
      final unreadB = _unreadByPartner[b.id] ?? 0;
      if (unreadA != unreadB) return unreadB.compareTo(unreadA);
      final an = '${a.firstName} ${a.lastName}'.trim().toLowerCase();
      final bn = '${b.firstName} ${b.lastName}'.trim().toLowerCase();
      return an.compareTo(bn);
    });
    return list;
  }

  void _showErrorSnackbar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),

        backgroundColor: Colors.red,

        behavior: SnackBarBehavior.floating,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _buildLoadingScreen() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,

        children: [
          SizedBox(
            width: 60,

            height: 60,

            child: CircularProgressIndicator(
              strokeWidth: 3,

              valueColor: AlwaysStoppedAnimation<Color>(
                AppColors.primary.withOpacity(0.8),
              ),
            ),
          ),

          SizedBox(height: 16),

          Text(
            'Chargement de vos conversations...',

            style: TextStyle(fontSize: 14, color: AppColors.primaryDark),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,

        children: [
          Icon(Icons.chat_bubble_outline, size: 80, color: Colors.grey[300]),

          SizedBox(height: 16),

          Text(
            'Aucune conversation',

            style: TextStyle(
              fontSize: 18,

              fontWeight: FontWeight.w600,

              color: AppColors.primaryDark,
            ),
          ),

          SizedBox(height: 8),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: 40),

            child: Text(
              'Commencez par faire un match love pour discuter',

              textAlign: TextAlign.center,

              style: TextStyle(color: Colors.grey),
            ),
          ),

          SizedBox(height: 20),

          ElevatedButton.icon(
            onPressed: () {
              if (widget.onAddFriendRequested != null) {
                widget.onAddFriendRequested!();
                return;
              }
              Navigator.pushNamed(context, '/home');
            },

            icon: Icon(Icons.favorite),

            label: Text('Faire un Love Check'),

            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,

              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFriendCard(Friend friend, int index) {
    final name = '${friend.firstName} ${friend.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final initials = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'U';
    final avatarUrl = _resolveAvatarUrl(friend.profileImageUrl);

    final lastSeen = friend.isOnline ? 'En ligne' : 'Vu recemment';

    final displayScore = _getDisplayScore(friend);
    final scoreColor = _getScoreColor(displayScore ?? 0);

    final isSelected = _selectedFriendIds.contains(friend.id);
    final unread = _unreadByPartner[friend.id] ?? 0;

    return Card(
      margin: EdgeInsets.symmetric(vertical: 6, horizontal: 12),

      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

      elevation: 2,

      child: InkWell(
        onTap: () async {
          if (_selectionMode) {
            _toggleFriendSelection(friend.id);
            return;
          }
          await _openConversation(friend, displayScore);
        },
        onLongPress: () {
          _toggleFriendSelection(friend.id);
        },

        borderRadius: BorderRadius.circular(16),

        child: Padding(
          padding: EdgeInsets.all(16),

          child: Row(
            children: [
              // Avatar
              Stack(
                children: [
                  Container(
                    width: 56,

                    height: 56,

                    decoration: BoxDecoration(
                      color: _getAvatarColor(friend.id),

                      shape: BoxShape.circle,

                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.2),

                          blurRadius: 6,

                          spreadRadius: 1,
                        ),
                      ],
                    ),

                    child: avatarUrl != null
                        ? ClipOval(
                            child: Image.network(
                              avatarUrl,
                              fit: BoxFit.cover,
                              width: 56,
                              height: 56,
                              errorBuilder: (_, __, ___) => Center(
                                child: Text(
                                  initials,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              initials,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                  ),

                  if (friend.isOnline)
                    Positioned(
                      right: 0,

                      bottom: 0,

                      child: Container(
                        width: 14,

                        height: 14,

                        decoration: BoxDecoration(
                          color: Colors.green,

                          shape: BoxShape.circle,

                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  if (isSelected)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.35),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_circle,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                ],
              ),

              SizedBox(width: 16),

              // Informations
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name.isNotEmpty ? name : 'Utilisateur',

                            style: TextStyle(
                              fontSize: 16,

                              fontWeight: FontWeight.w600,

                              color: Colors.black87,
                            ),
                          ),
                        ),

                        if (displayScore != null)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),

                            decoration: BoxDecoration(
                              color: scoreColor.withOpacity(0.1),

                              borderRadius: BorderRadius.circular(12),
                            ),

                            child: Row(
                              children: [
                                Icon(
                                  Icons.favorite,

                                  size: 12,

                                  color: scoreColor,
                                ),

                                SizedBox(width: 4),

                                Text(
                                  'Score: ${displayScore!.toStringAsFixed(0)}%',

                                  style: TextStyle(
                                    fontSize: 12,

                                    fontWeight: FontWeight.bold,

                                    color: scoreColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),

                    SizedBox(height: 4),

                    Row(
                      children: [
                        Icon(
                          friend.isOnline ? Icons.circle : Icons.access_time,

                          size: 12,

                          color: friend.isOnline ? Colors.green : Colors.grey,
                        ),

                        SizedBox(width: 4),

                        Flexible(
                          child: Text(
                            lastSeen,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: friend.isOnline
                                  ? Colors.green
                                  : Colors.grey,
                            ),
                          ),
                        ),
                        if (unread > 0) ...[
                          SizedBox(width: 8),
                          Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '$unread non lu(s)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              SizedBox(width: 12),

              // Indicateur de conversation
              _selectionMode
                  ? Icon(
                      isSelected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: isSelected ? AppColors.primary : Colors.grey,
                      size: 24,
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (unread > 0)
                          Container(
                            margin: EdgeInsets.only(right: 8),
                            padding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              unread > 99 ? '99+' : unread.toString(),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        Icon(Icons.chevron_right, color: Colors.grey, size: 24),
                      ],
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Color _getAvatarColor(int id) {
    final colors = [
      AppColors.primary,

      Color(0xFF9C27B0),

      Color(0xFF673AB7),

      Color(0xFF3F51B5),

      Color(0xFF2196F3),

      Color(0xFF00BCD4),

      Color(0xFF009688),

      Color(0xFF4CAF50),
    ];

    return colors[id % colors.length];
  }

  String? _resolveAvatarUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    final rel = url.startsWith('/') ? url.substring(1) : url;
    return Endpoints.mediaProxy(rel);
  }

  Color _getScoreColor(double score) {
    if (score >= 80) return Colors.green;

    if (score >= 60) return Colors.blue;

    if (score >= 40) return Colors.orange;

    return Colors.red;
  }

  double? _getDisplayScore(Friend friend) {
    if (_partnerScores.containsKey(friend.id)) {
      return _partnerScores[friend.id];
    }
    return friend.scoreGlobal;
  }

  Map<int, int> _mergeUnreadByPartner() {
    final merged = <int, int>{};
    final keys = <int>{
      ..._unreadByPartnerLive.keys,
      ..._unreadByPartnerApi.keys,
    };
    for (final key in keys) {
      final live = _unreadByPartnerLive[key] ?? 0;
      final api = _unreadByPartnerApi[key] ?? 0;
      final best = live > api ? live : api;
      if (best > 0) {
        merged[key] = best;
      }
    }
    return merged;
  }

  void _handleAuthStateChanged(User? user) {
    final nextUid = user?.uid;
    if (nextUid == _activeUid) return;
    _activeUid = nextUid;
    if (!mounted) return;
    if (nextUid == null) {
      _unreadByPartnerSub?.cancel();
      _unreadByPartnerApiSub?.cancel();
      setState(() {
        _friends = [];
        _unreadByPartner = <int, int>{};
        _unreadByPartnerLive = <int, int>{};
        _unreadByPartnerApi = <int, int>{};
      });
      return;
    }
    setState(() {
      _friends = [];
      _unreadByPartner = <int, int>{};
      _unreadByPartnerLive = <int, int>{};
      _unreadByPartnerApi = <int, int>{};
    });
    _bindUnreadByPartner();
    _loadFriends();
    _refreshUnreadByPartnerNow();
  }

  void _bindUnreadByPartner() {
    if (FirebaseAuth.instance.currentUser == null) {
      _unreadByPartnerSub?.cancel();
      _unreadByPartnerApiSub?.cancel();
      if (!mounted) return;
      setState(() {
        _unreadByPartner = <int, int>{};
        _unreadByPartnerLive = <int, int>{};
        _unreadByPartnerApi = <int, int>{};
      });
      return;
    }

    _unreadByPartnerSub?.cancel();
    _unreadByPartnerApiSub?.cancel();
    _unreadByPartnerSub = UserService.watchUnreadMessagesByPartner().listen((
      data,
    ) {
      if (!mounted) return;
      _unreadByPartnerLive = data;
      setState(() {
        _unreadByPartner = _mergeUnreadByPartner();
      });
    }, onError: (_) {});

    _unreadByPartnerApiSub = UserService.watchUnreadMessagesByPartnerFromApi()
        .listen(
          (data) {
            if (!mounted) return;
            _unreadByPartnerApi = data;
            setState(() {
              _unreadByPartner = _mergeUnreadByPartner();
            });
          },
          onError: (_) {
            // Keep live Firestore stream running even if API fails.
          },
        );
  }

  Future<void> _refreshUnreadByPartnerNow() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final data = await UserService.getUnreadMessagesByPartnerFromApi();
      if (!mounted) return;
      _unreadByPartnerApi = data;
      setState(() {
        _unreadByPartner = _mergeUnreadByPartner();
      });
    } catch (_) {}
  }

  bool get _selectionMode => _selectedFriendIds.isNotEmpty;

  void _toggleFriendSelection(int friendId) {
    setState(() {
      if (_selectedFriendIds.contains(friendId)) {
        _selectedFriendIds.remove(friendId);
      } else {
        _selectedFriendIds.add(friendId);
      }
    });
  }

  Future<void> _openConversation(Friend friend, double? displayScore) async {
    if (!friend.canChat) {
      _showErrorSnackbar(
        'Vous devez tous les deux repondre au questionnaire avant de discuter.',
      );
      return;
    }

    try {
      final convo = await UserService.createConversation(friend.id);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatDetailScreen(
            conversationId: convo.id,
            partner: convo.partner,
            scoreGlobal: displayScore,
            isOnline: friend.isOnline,
            onConversationRead: () {
              // Rafraîchir le nombre de messages non lus après avoir lu la conversation
              _refreshUnreadByPartnerNow();
            },
          ),
        ),
      );
      await _refreshUnreadByPartnerNow();
    } catch (e) {
      _showErrorSnackbar('Erreur: $e');
    }
  }

  Future<void> _clearSelectedConversations() async {
    if (_deletingSelected || _selectedFriendIds.isEmpty) return;
    final count = _selectedFriendIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Effacer les conversations'),
          content: Text(
            'Supprimer les messages des $count conversation(s) selectionnee(s) ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: Text('Effacer'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) return;

    setState(() => _deletingSelected = true);
    var cleared = 0;
    try {
      final selected = _selectedFriendIds.toList();
      for (final partnerId in selected) {
        final conversationId = await UserService.findConversationIdWithPartner(
          partnerId,
        );
        if (conversationId == null) continue;
        await UserService.clearConversation(conversationId);
        cleared++;
      }
      if (!mounted) return;
      setState(() {
        _selectedFriendIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cleared > 0
                ? '$cleared conversation(s) effacee(s).'
                : 'Aucune conversation a effacer.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _showErrorSnackbar('Erreur de suppression: $e');
    } finally {
      if (mounted) {
        setState(() => _deletingSelected = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // appBar: AppBar(

      //   title: Text(

      //     'Messages',

      //     style: TextStyle(

      //       fontWeight: FontWeight.bold,

      //       color: Colors.white,

      //     ),

      //   ),

      //   backgroundColor: AppColors.primary,

      //   elevation: 0,

      //   actions: [

      //     IconButton(

      //       icon: Icon(Icons.search, color: Colors.white),

      //       onPressed: () {},

      //     ),

      //     IconButton(

      //       icon: Icon(Icons.more_vert, color: Colors.white),

      //       onPressed: () {},

      //     ),

      //   ],

      // ),
      body: FadeTransition(
        opacity: _listEnterAnimation,
        child: ScaleTransition(
          scale: Tween<double>(
            begin: 0.98,
            end: 1.0,
          ).animate(_listEnterAnimation),
          child: _loading
              ? _buildLoadingScreen()
              : Column(
                  children: [
                    if (_selectionMode)
                      Container(
                        margin: EdgeInsets.fromLTRB(16, 16, 16, 0),
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.06),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_selectedFriendIds.length} selectionnee(s)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _deletingSelected
                                  ? null
                                  : _clearSelectedConversations,
                              icon: _deletingSelected
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(Icons.delete, color: Colors.red),
                              tooltip: 'Effacer',
                            ),
                            IconButton(
                              onPressed: () {
                                setState(() => _selectedFriendIds.clear());
                              },
                              icon: Icon(Icons.close, color: Colors.grey[700]),
                              tooltip: 'Annuler',
                            ),
                          ],
                        ),
                      ),
                    // Barre de recherche
                    Padding(
                      padding: EdgeInsets.all(16),
                      child: TextField(
                        onChanged: (value) =>
                            setState(() => _searchQuery = value),
                        decoration: InputDecoration(
                          hintText: 'Rechercher une conversation...',
                          prefixIcon: Icon(Icons.search, color: Colors.grey),
                          filled: true,
                          fillColor: Colors.grey[100],
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(25),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            vertical: 0,
                            horizontal: 20,
                          ),
                        ),
                      ),
                    ),

                    if (_unreadByPartner.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Container(
                          width: double.infinity,
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.orange.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.orange.withOpacity(0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.mark_chat_unread,
                                color: Colors.orange,
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${_unreadByPartner.values.fold<int>(0, (a, b) => a + b)} message(s) non lu(s)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.orange.shade800,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Liste des amis
                    if (_filteredFriends.isEmpty && !_loading)
                      Expanded(child: _buildEmptyState())
                    else
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _loadFriends,
                          color: AppColors.primary,
                          child: ListView.builder(
                            itemCount: _filteredFriends.length,
                            itemBuilder: (context, index) {
                              return _buildFriendCard(
                                _filteredFriends[index],
                                index,
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Nouvelle conversation - Bientot disponible'),

              backgroundColor: Colors.blue,
            ),
          );
        },

        backgroundColor: AppColors.primary,

        child: Icon(Icons.message, color: Colors.white),
      ),
    );
  }
}

class ChatDetailScreen extends StatefulWidget {
  final int conversationId;

  final UserSummary partner;

  final double? scoreGlobal;

  final bool isOnline;

  final VoidCallback? onConversationRead;

  ChatDetailScreen({
    super.key,

    required this.conversationId,

    required this.partner,

    this.scoreGlobal,

    required this.isOnline,
    this.onConversationRead,
  });

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen>
    with SingleTickerProviderStateMixin {
  final List<ChatMessage> _messages = [];

  final TextEditingController _messageController = TextEditingController();

  final ScrollController _scrollController = ScrollController();
  late final AnimationController _celebrateController;
  late final Animation<double> _celebrateAnimation;
  bool _showCelebrate = false;

  final ImagePicker _imagePicker = ImagePicker();

  WebSocketChannel? _channel;

  int _meId = 0;

  bool _isTyping = false;

  bool _sendingMedia = false;
  bool _sendingText = false;
  bool _clearingConversation = false;
  bool _deletingSelectedMessages = false;

  final Set<int> _messageIds = {};
  final Set<int> _selectedMessageIds = <int>{};

  @override
  void initState() {
    super.initState();

    _celebrateController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 900),
    );
    _celebrateAnimation = CurvedAnimation(
      parent: _celebrateController,
      curve: Curves.easeOutBack,
    );

    _initChat();
    _triggerCelebrate();
  }

  Future<void> _initChat() async {
    _meId = await ApiService.getUserId() ?? 0;

    final history = await UserService.getMessages(widget.conversationId);

    setState(() {
      _messages.clear();

      _messages.addAll(history.reversed);

      _messageIds
        ..clear()
        ..addAll(history.map((m) => m.id));
    });
    await UserService.markConversationReadLocal(widget.conversationId);
    if (_messages.isNotEmpty) {
      final latestId = _messages.first.id;
      try {
        await UserService.markConversationRead(
          widget.conversationId,
          lastMessageId: latestId,
        );
      } catch (_) {}
    }

    // Faire défiler vers le bas

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,

          duration: Duration(milliseconds: 300),

          curve: Curves.easeOut,
        );
      }
    });

    // Connexion WebSocket

    try {
      final token = await ApiService.getAccessToken();

      final base = Uri.parse(Endpoints.baseUrl);

      final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';

      final wsUri = Uri(
        scheme: wsScheme,

        host: base.host,

        port: base.hasPort ? base.port : (wsScheme == 'wss' ? 443 : 80),

        path: '/ws/chat/${widget.conversationId}/',

        queryParameters: {'token': token ?? ''},
      );

      _channel = WebSocketChannel.connect(wsUri);

      _channel!.stream.listen(
        (event) {
          final data = jsonDecode(event);

          final message = ChatMessage.fromJson(data);

          _insertMessage(message);
          _triggerCelebrate();

          // Faire défiler vers le nouveau message

          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,

              duration: Duration(milliseconds: 300),

              curve: Curves.easeOut,
            );
          }
        },

        onError: (error) {
          _showError('Erreur de connexion: $error');
        },

        onDone: () {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Connexion interrompue'),

                backgroundColor: Colors.orange,
              ),
            );
          }
        },
      );
    } catch (e) {
      _showError('Impossible de se connecter au chat: $e');
    }
  }

  void _insertMessage(ChatMessage message) {
    if (_messageIds.contains(message.id)) return;
    setState(() {
      _messageIds.add(message.id);
      _messages.insert(0, message);
    });
    if (message.senderId != _meId) {
      UserService.markConversationRead(
        widget.conversationId,
        lastMessageId: message.id,
      ).catchError((_) {});
      UserService.markConversationReadLocal(
        widget.conversationId,
      ).catchError((_) {});
    }
  }

  void _triggerCelebrate() {
    if (_showCelebrate) return;
    setState(() => _showCelebrate = true);
    _celebrateController.forward(from: 0).whenComplete(() {
      if (mounted) {
        setState(() => _showCelebrate = false);
      }
    });
  }

  Widget _buildCelebrateOverlay() {
    if (!_showCelebrate) return SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _celebrateAnimation,
          builder: (context, child) {
            final t = _celebrateAnimation.value;
            return Opacity(
              opacity: 1 - (t * 0.6),
              child: Stack(
                children: [
                  Positioned(
                    top: 40 - (t * 20),
                    left: 24 + (t * 10),
                    child: Transform.scale(
                      scale: 0.8 + (t * 0.4),
                      child: Icon(
                        Icons.favorite,
                        color: AppColors.primary,
                        size: 40,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 90 - (t * 30),
                    right: 30 + (t * 12),
                    child: Transform.scale(
                      scale: 0.7 + (t * 0.5),
                      child: Icon(
                        Icons.favorite,
                        color: AppColors.primaryDark,
                        size: 34,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 120 + (t * 20),
                    left: 40 - (t * 10),
                    child: Transform.scale(
                      scale: 0.7 + (t * 0.4),
                      child: Icon(
                        Icons.favorite,
                        color: AppColors.primary,
                        size: 36,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );
    }
  }

  bool get _messageSelectionMode => _selectedMessageIds.isNotEmpty;

  void _clearMessageSelection() {
    if (_selectedMessageIds.isEmpty) return;
    setState(() => _selectedMessageIds.clear());
  }

  void _toggleMessageSelection(ChatMessage message) {
    setState(() {
      if (_selectedMessageIds.contains(message.id)) {
        _selectedMessageIds.remove(message.id);
      } else {
        _selectedMessageIds.add(message.id);
      }
    });
  }

  Future<void> _deleteSelectedMessages() async {
    if (_deletingSelectedMessages || _selectedMessageIds.isEmpty) return;
    final count = _selectedMessageIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Effacer les messages'),
          content: Text(
            'Voulez-vous supprimer les $count message(s) selectionne(s) ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: Text('Effacer'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) return;

    setState(() => _deletingSelectedMessages = true);
    try {
      final ids = _selectedMessageIds.toList();
      final result = await UserService.deleteChatMessages(
        conversationId: widget.conversationId,
        messageIds: ids,
      );
      if (!mounted) return;
      final deleted = result['deleted'] ?? 0;
      final skipped = result['skipped'] ?? 0;
      final deletedIds = _messages
          .where((m) => ids.contains(m.id) && m.senderId == _meId)
          .map((m) => m.id)
          .toSet();
      setState(() {
        _messages.removeWhere((m) => deletedIds.contains(m.id));
        _messageIds.removeWhere((id) => deletedIds.contains(id));
        _selectedMessageIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deleted > 0
                ? '$deleted message(s) efface(s)${skipped > 0 ? ' | $skipped ignore(s)' : ''}.'
                : 'Aucun message efface.',
          ),
          backgroundColor: deleted > 0 ? Colors.green : Colors.orange,
        ),
      );
    } catch (e) {
      _showError('Erreur de suppression: $e');
    } finally {
      if (mounted) {
        setState(() => _deletingSelectedMessages = false);
      }
    }
  }

  Future<void> _openPartnerProfile() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PublicProfileScreen(user: widget.partner),
      ),
    );
  }

  Future<void> _confirmAndClearConversation() async {
    if (_clearingConversation) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Effacer la conversation'),
          content: Text(
            'Voulez-vous vraiment supprimer tous les messages de cette conversation ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: Text('Effacer'),
            ),
          ],
        );
      },
    );

    if (confirm != true || !mounted) return;

    setState(() => _clearingConversation = true);
    try {
      await UserService.clearConversation(widget.conversationId);
      if (!mounted) return;
      setState(() {
        _messages.clear();
        _messageIds.clear();
        _selectedMessageIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Conversation effacee'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      _showError('Erreur lors de la suppression: $e');
    } finally {
      if (mounted) {
        setState(() => _clearingConversation = false);
      }
    }
  }

  Future<void> _onMenuSelected(String value) async {
    if (value == 'profile') {
      await _openPartnerProfile();
      return;
    }
    if (value == 'clear') {
      await _confirmAndClearConversation();
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sendingText || _messageSelectionMode) return;

    setState(() {
      _sendingText = true;
    });

    try {
      final message = await UserService.sendChatMedia(
        conversationId: widget.conversationId,
        text: text,
        mediaType: 'text',
      );
      _insertMessage(message);
      _triggerCelebrate();
      _messageController.clear();
      if (mounted) {
        setState(() => _isTyping = false);
      }
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      _showError('Erreur d\'envoi du message: $e');
    } finally {
      if (mounted) {
        setState(() => _sendingText = false);
      }
    }
  }

  Future<void> _showAttachSheet() async {
    if (_sendingMedia || _messageSelectionMode) return;

    showModalBottomSheet(
      context: context,

      backgroundColor: Colors.white,

      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),

      builder: (_) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(16),

          child: Wrap(
            spacing: 16,

            runSpacing: 16,

            children: [
              _buildAttachTile(
                icon: Icons.image,

                label: 'Photo',

                color: AppColors.primary,

                onTap: () async {
                  Navigator.pop(context);

                  await _pickImage(ImageSource.gallery);
                },
              ),

              _buildAttachTile(
                icon: Icons.photo_camera,

                label: 'Camera',

                color: Colors.deepPurple,

                onTap: () async {
                  Navigator.pop(context);

                  await _pickImage(ImageSource.camera);
                },
              ),

              _buildAttachTile(
                icon: Icons.videocam,

                label: 'Video',

                color: Colors.blue,

                onTap: () async {
                  Navigator.pop(context);

                  await _pickVideo(ImageSource.gallery);
                },
              ),
              _buildAttachTile(
                icon: Icons.emoji_emotions_rounded,
                label: 'Emoji amour',
                color: Colors.pink,
                onTap: () async {
                  Navigator.pop(context);
                  await _showLoveEmojiSheet();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLoveEmojiSheet() async {
    if (_sendingText || _sendingMedia || _messageSelectionMode) return;
    const emojis = <String>[
      '❤️',
      '💖',
      '💕',
      '💘',
      '💝',
      '💞',
      '😍',
      '🥰',
      '😘',
      '💋',
      '🌹',
      '💍',
      '👩‍❤️‍👨',
      '💑',
      '🫶',
      '✨❤️✨',
      'Mon amour ❤️',
      'Tu me manques 💕',
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 14, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Emojis & stickers amour',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
                SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  itemCount: emojis.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.9,
                  ),
                  itemBuilder: (context, index) {
                    final emoji = emojis[index];
                    return InkWell(
                      onTap: () async {
                        Navigator.pop(context);
                        await _sendEmojiMessage(emoji);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.pink.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.pink.withOpacity(0.18),
                          ),
                        ),
                        child: Text(
                          emoji,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 20),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _sendEmojiMessage(String emoji) async {
    if (_sendingText || _messageSelectionMode) return;
    setState(() => _sendingText = true);
    try {
      final message = await UserService.sendChatMedia(
        conversationId: widget.conversationId,
        text: emoji,
        mediaType: 'text',
      );
      _insertMessage(message);
      _triggerCelebrate();
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      _showError('Erreur d\'envoi emoji: $e');
    } finally {
      if (mounted) setState(() => _sendingText = false);
    }
  }

  Widget _buildAttachTile({
    required IconData icon,

    required String label,

    required Color color,

    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,

      borderRadius: BorderRadius.circular(16),

      child: Container(
        width: 120,

        padding: EdgeInsets.symmetric(vertical: 16),

        decoration: BoxDecoration(
          color: color.withOpacity(0.1),

          borderRadius: BorderRadius.circular(16),
        ),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            CircleAvatar(
              radius: 22,

              backgroundColor: color,

              child: Icon(icon, color: Colors.white, size: 22),
            ),

            SizedBox(height: 8),

            Text(
              label,

              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    final file = await _imagePicker.pickImage(source: source, imageQuality: 85);

    if (file == null) return;

    await _sendMedia(file.path, 'image');
  }

  Future<void> _pickVideo(ImageSource source) async {
    final file = await _imagePicker.pickVideo(
      source: source,

      maxDuration: Duration(minutes: 3),
    );

    if (file == null) return;

    await _sendMedia(file.path, 'video');
  }

  Future<void> _sendMedia(String path, String type) async {
    setState(() => _sendingMedia = true);

    try {
      final message = await UserService.sendChatMedia(
        conversationId: widget.conversationId,

        mediaPath: path,

        mediaType: type,
      );

      _insertMessage(message);
      _triggerCelebrate();

      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,

          duration: Duration(milliseconds: 300),

          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      _showError('Erreur d\'envoi du media: $e');
    } finally {
      if (mounted) setState(() => _sendingMedia = false);
    }
  }

  void _onTextChanged(String text) {
    setState(() => _isTyping = text.isNotEmpty);
  }

  String _getScoreMessage(double score) {
    if (score >= 90)
      return 'Amour parfait ! Vous etes faits l\'un pour l\'autre.';

    if (score >= 70)
      return 'Excellente compatibilite ! Votre connexion est tres forte.';

    if (score >= 50)
      return 'Bonne harmonie ! Continuez a nourrir votre relation.';

    if (score >= 30)
      return 'Compatibilite moyenne. Travaillez sur votre communication.';

    return 'Relation fragile. Discutez et comprenez-vous mutuellement.';
  }

  Widget _buildMessageBubble(ChatMessage message, bool isMe) {
    final mediaWidget = _buildMediaContent(message, isMe);
    final selected = _selectedMessageIds.contains(message.id);
    final hasText = message.text.trim().isNotEmpty;
    final mediaOnly = mediaWidget != null && !hasText;

    return GestureDetector(
      onLongPress: () => _toggleMessageSelection(message),
      onTap: _messageSelectionMode
          ? () => _toggleMessageSelection(message)
          : null,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: 2, horizontal: 6),
        child: Row(
          mainAxisAlignment: isMe
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (!isMe) SizedBox(width: 18),
            Flexible(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.75,
                ),
                padding: mediaOnly
                    ? EdgeInsets.zero
                    : EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: mediaOnly
                      ? Colors.transparent
                      : (isMe ? AppColors.primary : Colors.white),
                  borderRadius: BorderRadius.circular(mediaOnly ? 12 : 18),
                  border: (!mediaOnly && selected)
                      ? Border.all(color: AppColors.primaryDark, width: 2)
                      : null,
                  boxShadow: mediaOnly
                      ? []
                      : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.1),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (mediaWidget != null) ...[
                      mediaWidget,
                      if (hasText) SizedBox(height: 8),
                    ],
                    if (hasText)
                      Text(
                        message.text,
                        style: TextStyle(
                          fontSize: 16,
                          color: isMe ? Colors.white : Colors.black87,
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: mediaOnly ? 5 : 3,
                        left: mediaOnly ? 4 : 0,
                        right: mediaOnly ? 4 : 0,
                      ),
                      child: Text(
                        _formatTimeString(message.createdAt),
                        style: TextStyle(
                          fontSize: 11,
                          color: mediaOnly
                              ? Colors.grey
                              : (isMe
                                    ? Colors.white.withOpacity(0.7)
                                    : Colors.grey),
                        ),
                      ),
                    ),
                    if (selected)
                      Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Icon(
                          Icons.check_circle,
                          size: 14,
                          color: mediaOnly
                              ? AppColors.primaryDark
                              : (isMe ? Colors.white : AppColors.primaryDark),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (isMe) SizedBox(width: 18),
          ],
        ),
      ),
    );
  }

  String _formatTimeString(String value) {
    try {
      final date = DateTime.parse(value).toLocal();
      final hh = date.hour.toString().padLeft(2, '0');
      final mm = date.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    } catch (_) {
      return '';
    }
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _formatDateChip(String value) {
    DateTime? date;
    try {
      date = DateTime.parse(value).toLocal();
    } catch (_) {}
    if (date == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    if (_isSameDay(today, d)) return 'Aujourd\'hui';
    final yesterday = today.subtract(Duration(days: 1));
    if (_isSameDay(yesterday, d)) return 'Hier';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Widget? _buildMediaContent(ChatMessage message, bool isMe) {
    final mediaType = message.mediaType ?? 'text';

    final mediaUrl = _resolveMediaUrl(message.mediaUrl);

    if (mediaUrl == null || mediaType == 'text') return null;

    if (mediaType == 'image') {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),

        child: Image.network(
          mediaUrl,

          width: 220,

          height: 220,

          fit: BoxFit.cover,

          errorBuilder: (_, __, ___) => SizedBox(
            width: 220,

            height: 220,

            child: Center(child: Icon(Icons.broken_image)),
          ),
        ),
      );
    }

    if (mediaType == 'video') {
      return _VideoMessageTile(url: mediaUrl, isMe: isMe);
    }

    if (mediaType == 'audio') {
      return _AudioMessageTile(url: mediaUrl, isMe: isMe);
    }

    return null;
  }

  String? _resolveMediaUrl(String? url) {
    if (url == null || url.isEmpty) return null;

    if (url.startsWith('http')) return url;

    final rel = url.startsWith('/') ? url.substring(1) : url;

    return Endpoints.mediaProxy(rel);
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.partner.firstName} ${widget.partner.lastName}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ');

    final initials = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'U';
    final avatarUrl = _resolveMediaUrl(widget.partner.profileImageUrl);
    final normalTitle = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: widget.isOnline ? Colors.green : Colors.grey,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: avatarUrl != null
              ? ClipOval(
                  child: Image.network(
                    avatarUrl,
                    fit: BoxFit.cover,
                    width: 40,
                    height: 40,
                    errorBuilder: (_, __, ___) => Center(
                      child: Text(
                        initials,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Text(
                    initials,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name.isNotEmpty ? name : 'Discussion',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 8,
                    color: widget.isOnline
                        ? Colors.greenAccent
                        : Colors.white54,
                  ),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.isOnline ? 'En ligne' : 'Hors ligne',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        leading: _messageSelectionMode
            ? IconButton(
                icon: Icon(Icons.arrow_back, color: Colors.white),
                onPressed: _clearMessageSelection,
              )
            : null,
        title: _messageSelectionMode
            ? Text(
                '${_selectedMessageIds.length} selectionne(s)',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              )
            : normalTitle,

        backgroundColor: AppColors.primary,

        elevation: 0,

        actions: _messageSelectionMode
            ? [
                IconButton(
                  tooltip: 'Effacer',
                  onPressed: _deletingSelectedMessages
                      ? null
                      : _deleteSelectedMessages,
                  icon: _deletingSelectedMessages
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Icon(Icons.delete, color: Colors.white),
                ),
                IconButton(
                  tooltip: 'Annuler',
                  onPressed: _clearMessageSelection,
                  icon: Icon(Icons.close, color: Colors.white),
                ),
              ]
            : [
                PopupMenuButton(
                  icon: Icon(Icons.more_vert, color: Colors.white),
                  onSelected: (value) => _onMenuSelected(value.toString()),

                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'profile',

                      child: Row(
                        children: [
                          Icon(Icons.person, color: Colors.blue),

                          SizedBox(width: 8),

                          Text('Voir le profil'),
                        ],
                      ),
                    ),

                    PopupMenuItem(
                      value: 'clear',

                      child: Row(
                        children: [
                          if (_clearingConversation)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Icon(Icons.delete, color: Colors.red),

                          SizedBox(width: 8),

                          Text('Effacer la conversation'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
      ),

      body: Stack(
        children: [
          Column(
            children: [
              // En-tête avec score
              if (widget.scoreGlobal != null)
                Container(
                  padding: EdgeInsets.all(12),

                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,

                      end: Alignment.bottomRight,

                      colors: [
                        AppColors.primary.withOpacity(0.1),

                        AppColors.primaryDark.withOpacity(0.05),
                      ],
                    ),

                    border: Border(
                      bottom: BorderSide(color: Colors.grey[200]!),
                    ),
                  ),

                  child: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(8),

                        decoration: BoxDecoration(
                          color: AppColors.primary,

                          shape: BoxShape.circle,
                        ),

                        child: Icon(
                          Icons.favorite,

                          color: Colors.white,

                          size: 20,
                        ),
                      ),

                      SizedBox(width: 12),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [
                            RichText(
                              text: TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Score de compatibilite: ',

                                    style: TextStyle(
                                      color: Colors.black87,

                                      fontSize: 14,
                                    ),
                                  ),

                                  TextSpan(
                                    text:
                                        '${widget.scoreGlobal!.toStringAsFixed(1)}%',

                                    style: TextStyle(
                                      color: _getScoreColor(
                                        widget.scoreGlobal!,
                                      ),

                                      fontSize: 14,

                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            SizedBox(height: 2),

                            Text(
                              _getScoreMessage(widget.scoreGlobal!),

                              style: TextStyle(
                                fontSize: 12,

                                color: Colors.black54,
                              ),

                              maxLines: 2,

                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              // Messages
              Expanded(
                child: Container(
                  color: Colors.grey[50],

                  child: _messages.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,

                            children: [
                              Icon(
                                Icons.chat_bubble_outline,

                                size: 60,

                                color: Colors.grey[300],
                              ),

                              SizedBox(height: 16),

                              Text(
                                'Aucun message',

                                style: TextStyle(
                                  color: Colors.grey,

                                  fontSize: 16,
                                ),
                              ),

                              SizedBox(height: 8),

                              Text(
                                'Envoyez le premier message !',

                                style: TextStyle(
                                  color: Colors.grey,

                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,

                          reverse: true,

                          padding: EdgeInsets.symmetric(vertical: 8),

                          itemCount: _messages.length,

                          itemBuilder: (context, index) {
                            final message = _messages[index];

                            final isMe = message.senderId == _meId;
                            final isLast = index == _messages.length - 1;
                            final next = !isLast ? _messages[index + 1] : null;
                            bool showDateChip = isLast;
                            if (next != null) {
                              try {
                                final currentDate = DateTime.parse(
                                  message.createdAt,
                                ).toLocal();
                                final nextDate = DateTime.parse(
                                  next.createdAt,
                                ).toLocal();
                                showDateChip = !_isSameDay(
                                  currentDate,
                                  nextDate,
                                );
                              } catch (_) {
                                showDateChip = false;
                              }
                            }

                            return Column(
                              children: [
                                if (showDateChip)
                                  Padding(
                                    padding: EdgeInsets.symmetric(vertical: 6),
                                    child: Center(
                                      child: Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.withOpacity(0.2),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Text(
                                          _formatDateChip(message.createdAt),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.black54,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                _buildMessageBubble(message, isMe),
                              ],
                            );
                          },
                        ),
                ),
              ),

              // Zone de saisie
              if (!_messageSelectionMode)
                Container(
                  padding: EdgeInsets.all(8),

                  decoration: BoxDecoration(
                    color: Colors.white,

                    border: Border(top: BorderSide(color: Colors.grey[200]!)),

                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),

                        blurRadius: 8,

                        offset: Offset(0, -2),
                      ),
                    ],
                  ),

                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.add_circle_outline,
                          color: Colors.grey[600],
                        ),

                        onPressed: _sendingText ? null : _showAttachSheet,
                      ),

                      Expanded(
                        child: TextField(
                          controller: _messageController,

                          onChanged: _onTextChanged,

                          maxLines: null,

                          keyboardType: TextInputType.multiline,

                          decoration: InputDecoration(
                            hintText: 'Tapez votre message...',

                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(25),

                              borderSide: BorderSide.none,
                            ),

                            filled: true,

                            fillColor: Colors.grey[100],

                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 20,

                              vertical: 12,
                            ),
                          ),
                        ),
                      ),

                      IconButton(
                        icon: _sendingText
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppColors.primary,
                                  ),
                                ),
                              )
                            : Icon(Icons.send, color: AppColors.primary),

                        onPressed: (_isTyping && !_sendingText)
                            ? () {
                                _sendMessage();
                              }
                            : null,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          _buildCelebrateOverlay(),
        ],
      ),
    );
  }

  Color _getScoreColor(double score) {
    if (score >= 80) return Colors.green;

    if (score >= 60) return Colors.blue;

    if (score >= 40) return Colors.orange;

    return Colors.red;
  }

  @override
  void dispose() {
    _celebrateController.dispose();
    _messageController.dispose();

    _scrollController.dispose();

    _channel?.sink.close();

    // Appeler le callback quand l'utilisateur quitte la conversation
    widget.onConversationRead?.call();

    super.dispose();
  }
}

class _AudioMessageTile extends StatefulWidget {
  final String url;

  final bool isMe;

  _AudioMessageTile({required this.url, required this.isMe});

  @override
  State<_AudioMessageTile> createState() => _AudioMessageTileState();
}

class _AudioMessageTileState extends State<_AudioMessageTile> {
  final AudioPlayer _player = AudioPlayer();

  bool _isPlaying = false;

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();

    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlaying = false);
    });
  }

  Future<void> _toggle() async {
    setState(() => _isLoading = true);

    try {
      if (_isPlaying) {
        await _player.pause();

        setState(() => _isPlaying = false);
      } else {
        await _player.play(UrlSource(widget.url));

        setState(() => _isPlaying = true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _player.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),

      decoration: BoxDecoration(
        color: widget.isMe ? Colors.white24 : Colors.grey[100],

        borderRadius: BorderRadius.circular(12),
      ),

      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: [
          IconButton(
            icon: _isLoading
                ? SizedBox(
                    width: 18,

                    height: 18,

                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _isPlaying ? Icons.pause_circle : Icons.play_circle,

                    color: widget.isMe ? Colors.white : AppColors.primary,
                  ),

            onPressed: _isLoading ? null : _toggle,
          ),

          SizedBox(width: 8),

          Text(
            'Message vocal',

            style: TextStyle(
              color: widget.isMe ? Colors.white : Colors.black87,

              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoMessageTile extends StatefulWidget {
  final String url;

  final bool isMe;

  _VideoMessageTile({required this.url, required this.isMe});

  @override
  State<_VideoMessageTile> createState() => _VideoMessageTileState();
}

class _VideoMessageTileState extends State<_VideoMessageTile> {
  VideoPlayerController? _controller;

  bool _loading = true;

  bool _error = false;

  @override
  void initState() {
    super.initState();

    _init();
  }

  Future<void> _init() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
      );

      await controller.initialize();

      controller.setLooping(false);

      if (!mounted) return;

      setState(() {
        _controller = controller;

        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _loading = false;

        _error = true;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return SizedBox(
        width: 220,

        height: 180,

        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error || _controller == null) {
      return SizedBox(
        width: 220,

        height: 180,

        child: Center(child: Icon(Icons.broken_image)),
      );
    }

    final controller = _controller!;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),

      child: Stack(
        alignment: Alignment.center,

        children: [
          SizedBox(width: 220, height: 180, child: VideoPlayer(controller)),

          IconButton(
            icon: Icon(
              controller.value.isPlaying
                  ? Icons.pause_circle
                  : Icons.play_circle,

              size: 42,

              color: Colors.white,
            ),

            onPressed: () {
              setState(() {
                controller.value.isPlaying
                    ? controller.pause()
                    : controller.play();
              });
            },
          ),
        ],
      ),
    );
  }
}
