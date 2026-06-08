import '../theme/app_colors.dart';


import 'package:flutter/material.dart';


import '../services/user_service.dart';


import '../models/social.dart';


import 'match_guess_screen.dart';





class InvitationsScreen extends StatefulWidget {


  final ValueChanged<int>? onPendingChanged;
  final bool showUsersTab;
  final int initialTab;





  InvitationsScreen({
    super.key,
    this.onPendingChanged,
    this.showUsersTab = true,
    this.initialTab = 0,
  });





  @override


  State<InvitationsScreen> createState() => _InvitationsScreenState();


}





class _InvitationsScreenState extends State<InvitationsScreen> {


  bool _loading = true;


  List<UserSummary> _users = [];


  List<Invitation> _received = [];


  List<Invitation> _sent = [];


  List<MatchScore> _matches = [];


  List<AppNotification> _notifications = [];


  bool _autoOpenedMatch = false;


  final Set<int> _dismissedMatchIds = {};


  int _selectedTab = 0; // 0: Reçues, 1: Envoyées, 2: Utilisateurs


  final TextEditingController _searchController = TextEditingController();


  String _searchQuery = "";


  List<IconData> get _tabIcons => widget.showUsersTab
      ? [
        Icons.mark_unread_chat_alt, // Reçues - style moderne
        Icons.send_and_archive,     // Envoyées - style moderne
        Icons.supervisor_account,   // Utilisateurs - style moderne
      ]
      : [
        Icons.mark_unread_chat_alt,
        Icons.send_and_archive,
      ];


  List<String> get _tabLabels => widget.showUsersTab
      ? ['Reçues', 'Envoyées', 'Utilisateurs']
      : ['Reçues', 'Envoyées'];


  List<String> get _tabTooltips => widget.showUsersTab
      ? ['Invitations reçues', 'Invitations envoyées', 'Liste des utilisateurs']
      : ['Invitations reçues', 'Invitations envoyées'];


  int get _tabCount => _tabLabels.length;





  @override


  void initState() {


    super.initState();
    _selectedTab = widget.initialTab;
    if (!widget.showUsersTab && _selectedTab > 1) {
      _selectedTab = 0;
    }


    _loadData();


  }





  @override


  void dispose() {


    _searchController.dispose();


    super.dispose();


  }





  Future<void> _loadData() async {


    setState(() => _loading = true);


    try {


      final users = await UserService.getUsers();


      final inv = await UserService.getInvitations();


      final matches = await UserService.getMatches();


      final notifications = await UserService.getNotifications();


      setState(() {


        _users = users;


        _received = inv['received'];


        _sent = inv['sent'];


        _matches = matches;


        _notifications = notifications;


        _loading = false;


      });





      final receivedCount = _received.length;


      widget.onPendingChanged?.call(receivedCount);


      


      if (mounted && _received.isNotEmpty) {


        WidgetsBinding.instance.addPostFrameCallback((_) {


          if (!mounted) return;


          _showNotification();


        });


      }





      _tryOpenMatchFromNotification();


    } catch (e) {


      setState(() => _loading = false);


      if (mounted) {


        _showError('Erreur de chargement: $e');


      }


    }


  }





  List<UserSummary> get _filteredUsers {


    final query = _searchQuery.trim().toLowerCase();


    if (query.isEmpty) return _users;


    return _users.where((u) {


      final hay = "${u.firstName} ${u.lastName} ${u.email}".toLowerCase();


      return hay.contains(query);


    }).toList();


  }





  void _openSearch() {


    _searchController.text = _searchQuery;


    showModalBottomSheet(


      context: context,


      isScrollControlled: true,


      backgroundColor: Colors.white,


      shape: RoundedRectangleBorder(


        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),


      ),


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


              Row(


                children: [


                  Icon(Icons.search, color: AppColors.primary),


                  SizedBox(width: 8),


                  Text(


                    "Rechercher un utilisateur",


                    style: TextStyle(


                      fontSize: 16,


                      fontWeight: FontWeight.bold,


                      color: AppColors.primaryDark,


                    ),


                  ),


                  Spacer(),


                  IconButton(


                    icon: Icon(Icons.close),


                    onPressed: () => Navigator.pop(context),


                  ),


                ],


              ),


              SizedBox(height: 8),


              TextField(


                controller: _searchController,


                autofocus: true,


                decoration: InputDecoration(


                  hintText: "Nom, prénom ou email",


                  prefixIcon: Icon(Icons.person_search),


                  suffixIcon: _searchController.text.isEmpty


                      ? null


                      : IconButton(


                          icon: Icon(Icons.clear),


                          onPressed: () {


                            _searchController.clear();


                            setState(() => _searchQuery = "");


                          },


                        ),


                  border: OutlineInputBorder(


                    borderRadius: BorderRadius.circular(12),


                  ),


                ),


                onChanged: (value) {


                  setState(() => _searchQuery = value);


                },


                onSubmitted: (_) => Navigator.pop(context),


              ),


              SizedBox(height: 12),


              Align(


                alignment: Alignment.centerRight,


                child: Text(


                  "${_filteredUsers.length} résultat(s)",


                  style: TextStyle(color: Colors.grey[600]),


                ),


              ),


            ],


          ),


        );


      },


    );


  }





  void _showNotification() {


    final messenger = ScaffoldMessenger.of(context);


    final receivedCount = _received.length;


    if (receivedCount == 0) return;


    messenger.showSnackBar(


      SnackBar(


        content: Row(


          children: [


            Icon(Icons.notifications_active, color: Colors.white),


            SizedBox(width: 12),


            Expanded(


              child: Text(


                '$receivedCount invitation(s) reçue(s)',


                style: TextStyle(fontWeight: FontWeight.w500),


              ),


            ),


          ],


        ),


        backgroundColor: AppColors.primary,


        behavior: SnackBarBehavior.floating,


        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),


        duration: Duration(seconds: 4),


        action: SnackBarAction(


          label: 'VOIR',


          textColor: Colors.white,


          onPressed: () {


            setState(() => _selectedTab = 0);


          },


        ),


      ),


    );


  }





  void _showError(String message) {


    ScaffoldMessenger.of(context).showSnackBar(


      SnackBar(


        content: Row(


          children: [


            Icon(Icons.error_outline, color: Colors.white),


            SizedBox(width: 12),


            Expanded(child: Text(message)),


          ],


        ),


        backgroundColor: Colors.red,


        behavior: SnackBarBehavior.floating,


        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),


      ),


    );


  }





  void _showSuccess(String message) {


    ScaffoldMessenger.of(context).showSnackBar(


      SnackBar(


        content: Row(


          children: [


            Icon(Icons.check_circle, color: Colors.white),


            SizedBox(width: 12),


            Expanded(child: Text(message)),


          ],


        ),


        backgroundColor: Colors.green,


        behavior: SnackBarBehavior.floating,


        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),


      ),


    );


  }





  bool _hasPendingInvitation(int userId) {


    return _sent.any((i) => i.toUser.id == userId && i.status == 'pending');


  }





  Future<void> _sendInvitation(int userId, String userName) async {


    try {


      await UserService.sendInvitation(userId);


      _showSuccess('Invitation envoyée à $userName');


      await _loadData();


    } catch (e) {


      _showError('Erreur: $e');


    }


  }





  Future<void> _cancelInvitation(int userId) async {


    try {


      final invitation = _sent.firstWhere(


        (i) => i.toUser.id == userId && i.status == 'pending',


      );


      await UserService.respondInvitation(invitation.id, 'canceled');


      _showSuccess('Invitation annulée');


      await _loadData();


    } catch (e) {


      _showError('Erreur: $e');


    }


  }





  Future<void> _respondToInvitation(Invitation invitation, String response) async {


    try {


      final data = await UserService.respondInvitation(invitation.id, response);


      final matchId = (data['match_id'] as num?)?.toInt();


      final action = response == 'accepted' ? 'acceptée' : 'refusée';


      _showSuccess('Invitation $action');


      await _loadData();


      if (response == 'accepted' && mounted) {


        if (matchId != null) {


          Navigator.push(


            context,


            MaterialPageRoute(


              builder: (_) => MatchGuessScreen(
                matchId: matchId,
                partner: _partnerForMatch(
                  matchId,
                  fallbackName: '${invitation.fromUser.firstName} ${invitation.fromUser.lastName}'.trim(),
                ),
              ),


            ),


          );


        }


      }


    } catch (e) {


      _showError('Erreur: $e');


    }


  }





  void _tryOpenMatchFromNotification() {


    if (!mounted || _autoOpenedMatch) return;


    final pending = _notifications.firstWhere(


      (n) =>


          !n.isRead &&


          n.type == 'system' &&


          (n.data?['match_id'] != null) &&


          !_dismissedMatchIds.contains(int.tryParse(n.data?['match_id']?.toString() ?? '')),


      orElse: () => AppNotification(


        id: 0,


        title: '',


        message: '',


        type: '',


        isRead: true,


        createdAt: '',


      ),


    );


    if (pending.isRead || pending.id == 0) return;





    final matchIdRaw = pending.data?['match_id']?.toString();


    final matchId = matchIdRaw != null ? int.tryParse(matchIdRaw) : null;


    if (matchId == null) return;


    if (_isMatchComplete(matchId) || _isMatchAnsweredByUser(matchId)) return;





    _autoOpenedMatch = true;


    WidgetsBinding.instance.addPostFrameCallback((_) async {


      if (!mounted) return;


      await UserService.notificationRead(pending.id);


      await Navigator.push(


        context,


        MaterialPageRoute(


          builder: (_) => MatchGuessScreen(
            matchId: matchId,
            partner: _partnerForMatch(matchId),
          ),


        ),


      );


      if (mounted) {


        setState(() => _dismissedMatchIds.add(matchId));


      }


    });


  }





  List<int> _pendingMatchIds() {


    final ids = <int>{};


    for (final n in _notifications) {


      final matchIdRaw = n.data?['match_id']?.toString();


      final matchId = matchIdRaw != null ? int.tryParse(matchIdRaw) : null;


      if (matchId == null) continue;


      if (_isMatchComplete(matchId) || _isMatchAnsweredByUser(matchId)) {
        continue;
      }


      if (_dismissedMatchIds.contains(matchId)) continue;


      ids.add(matchId);


    }


    return ids.toList();


  }





  bool _isMatchComplete(int matchId) {


    final match = _matches.firstWhere(


      (m) => m.id == matchId,


      orElse: () => MatchScore(


        id: matchId,


        partner: UserSummary(id: 0, email: '', firstName: '', lastName: ''),


        status: '',


        completedForUser: false,


        scheduledForUser: null,


      ),


    );


    return (match.scoreA != null && match.scoreB != null);


  }

  bool _isMatchAnsweredByUser(int matchId) {
    final match = _matches.where((m) => m.id == matchId).toList();
    if (match.isEmpty) return false;
    return match.first.completedForUser;
  }

  UserSummary _partnerForMatch(int matchId, {String? fallbackName}) {
    final match = _matches.where((m) => m.id == matchId).toList();
    if (match.isNotEmpty) {
      return match.first.partner;
    }
    final raw = (fallbackName ?? '').trim();
    if (raw.isEmpty) {
      return UserSummary(id: 0, email: '', firstName: 'Partenaire', lastName: '');
    }
    final parts = raw.split(' ').where((p) => p.trim().isNotEmpty).toList();
    final first = parts.isNotEmpty ? parts.first : 'Partenaire';
    final last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    return UserSummary(id: 0, email: '', firstName: first, lastName: last);
  }





  String _partnerNameFromNotification(int matchId) {


    final notif = _notifications.firstWhere(


      (n) => n.data?['match_id']?.toString() == matchId.toString(),


      orElse: () => AppNotification(


        id: 0,


        title: '',


        message: '',


        type: '',


        isRead: true,


        createdAt: '',


      ),


    );


    final partnerIdRaw = notif.data?['partner_id']?.toString();


    final partnerId = partnerIdRaw != null ? int.tryParse(partnerIdRaw) : null;


    if (partnerId == null) return 'Partenaire';


    final partner = _users.firstWhere(


      (u) => u.id == partnerId,


      orElse: () => UserSummary(id: partnerId, email: '', firstName: 'Partenaire', lastName: ''),


    );


    final name = '${partner.firstName} ${partner.lastName}'.trim();


    return name.isEmpty ? 'Partenaire' : name;


  }





  Widget _buildUserAvatar(String firstName, {double size = 50}) {


    return CircleAvatar(


      radius: size / 2,


      backgroundColor: _getAvatarColor(firstName),


      child: Text(


        firstName.isNotEmpty ? firstName[0].toUpperCase() : '?',


        style: TextStyle(


          color: Colors.white,


          fontSize: size * 0.4,


          fontWeight: FontWeight.bold,


        ),


      ),


    );


  }





  Color _getAvatarColor(String name) {


    final colors = [


      AppColors.primary, // Pink


      Color(0xFF2196F3), // Blue


      Color(0xFF4CAF50), // Green


      Color(0xFFFF9800), // Orange


      Color(0xFF9C27B0), // Purple


      Color(0xFF00BCD4), // Cyan


      Color(0xFF3F51B5), // Indigo


    ];


    return colors[name.length % colors.length];


  }





  Widget _buildLoadingScreen() {


    return Scaffold(


      backgroundColor: Theme.of(context).scaffoldBackgroundColor,


      body: Center(


        child: Column(


          mainAxisAlignment: MainAxisAlignment.center,


          children: [


            CircularProgressIndicator(


              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),


            ),


            SizedBox(height: 20),


            Text(


              'Chargement des invitations...',


              style: TextStyle(


                color: AppColors.primaryDark,


                fontSize: 16,


              ),


            ),


          ],


        ),


      ),


    );


  }





  Widget _buildEmptyState(String title, String subtitle, IconData icon) {


    return Center(


      child: Column(


        mainAxisAlignment: MainAxisAlignment.center,


        children: [


          Icon(


            icon,


            size: 80,


            color: AppColors.primary.withOpacity(0.5),


          ),


          SizedBox(height: 20),


          Text(


            title,


            style: TextStyle(


              fontSize: 22,


              fontWeight: FontWeight.bold,


              color: AppColors.primaryDark,


            ),


          ),


          SizedBox(height: 10),


          Text(


            subtitle,


            textAlign: TextAlign.center,


            style: TextStyle(


              fontSize: 16,


              color: AppColors.primaryDarker.withOpacity(0.8),


            ),


          ),


        ],


      ),


    );


  }





  Widget _buildReceivedInvitations() {


    if (_received.isEmpty) {


      return _buildEmptyState(


        'Aucune invitation reçue',


        'Les invitations que vous recevez apparaîtront ici',


        Icons.mark_email_unread_outlined,


      );


    }





    final pendingMatches = _pendingMatchIds();





    return ListView.separated(


      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),


      itemCount: _received.length + (pendingMatches.isNotEmpty ? 1 : 0),


      separatorBuilder: (context, index) => SizedBox(height: 12),


      itemBuilder: (context, index) {


        if (pendingMatches.isNotEmpty && index == 0) {


          final matchId = pendingMatches.first;


          final partnerName = _partnerNameFromNotification(matchId);


          return Container(


            padding: EdgeInsets.all(16),


            decoration: BoxDecoration(


              color: Colors.white,


              borderRadius: BorderRadius.circular(16),


              boxShadow: [


                BoxShadow(


                  color: AppColors.primary.withOpacity(0.1),


                  blurRadius: 10,


                  offset: Offset(0, 4),


                ),


              ],


            ),


            child: Row(


              children: [


                Icon(Icons.assignment, color: AppColors.primary),


                SizedBox(width: 12),


                Expanded(


                  child: Text(


                    'Questionnaire disponible pour $partnerName',


                    style: TextStyle(fontWeight: FontWeight.w600),


                  ),


                ),


                ElevatedButton(


                  onPressed: () async {


                    await Navigator.push(


                      context,


                      MaterialPageRoute(


                        builder: (_) => MatchGuessScreen(
                          matchId: matchId,
                          partner: _partnerForMatch(matchId, fallbackName: partnerName),
                        ),


                      ),


                    );


                    if (mounted) {


                      setState(() => _dismissedMatchIds.add(matchId));


                    }


                  },


                  style: ElevatedButton.styleFrom(


                    backgroundColor: AppColors.primary,


                  ),


                  child: Text('Remplir'),


                ),


              ],


            )


          );


        }





        final actualIndex = pendingMatches.isNotEmpty ? index - 1 : index;


        final invitation = _received[actualIndex];


        final name = '${invitation.fromUser.firstName} ${invitation.fromUser.lastName}'.trim();


        final status = invitation.status;





        return Container(


          decoration: BoxDecoration(


            color: Colors.white,


            borderRadius: BorderRadius.circular(16),


            boxShadow: [


              BoxShadow(


                color: AppColors.primary.withOpacity(0.1),


                blurRadius: 10,


                offset: Offset(0, 4),


              ),


            ],


            border: Border.all(color: AppColors.bgAlt.withOpacity(0.3)),


          ),


          child: ListTile(


            contentPadding: EdgeInsets.all(16),


            leading: _buildUserAvatar(invitation.fromUser.firstName),


            title: Text(


              name.isNotEmpty ? name : 'Utilisateur',


              style: TextStyle(


                fontWeight: FontWeight.bold,


                fontSize: 16,


                color: AppColors.primaryDark,


              ),


            ),


            subtitle: Column(


              crossAxisAlignment: CrossAxisAlignment.start,


              children: [


                SizedBox(height: 8),


                Container(


                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),


                  decoration: BoxDecoration(


                    color: Theme.of(context).scaffoldBackgroundColor,


                    borderRadius: BorderRadius.circular(20),


                  ),


                  child: Row(


                    mainAxisSize: MainAxisSize.min,


                    children: [


                      Icon(


                        status == 'accepted'


                            ? Icons.check_circle


                            : status == 'rejected'


                                ? Icons.cancel


                                : Icons.pending_actions,


                        size: 14,


                        color: status == 'accepted'


                            ? Colors.green


                            : status == 'rejected'


                                ? Colors.red


                                : AppColors.primary,


                      ),


                      SizedBox(width: 6),


                      Text(


                        status == 'accepted'


                            ? 'Acceptée'


                            : status == 'rejected'


                                ? 'Refusée'


                                : 'En attente',


                        style: TextStyle(


                          fontSize: 12,


                          color: status == 'accepted'


                              ? Colors.green


                              : status == 'rejected'


                                  ? Colors.red


                                  : AppColors.primaryDark,


                          fontWeight: FontWeight.w500,


                        ),


                      ),


                    ],


                  ),


                ),


              ],


            ),


            trailing: status == 'pending'


                ? Row(


                    mainAxisSize: MainAxisSize.min,


                    children: [


                      _buildActionButton(


                        icon: Icons.check_circle,


                        color: Colors.green,


                        onPressed: () => _respondToInvitation(invitation, 'accepted'),


                        tooltip: 'Accepter',


                      ),


                      SizedBox(width: 8),


                      _buildActionButton(


                        icon: Icons.cancel,


                        color: Colors.red,


                        onPressed: () => _respondToInvitation(invitation, 'rejected'),


                        tooltip: 'Refuser',


                      ),


                    ],


                  )


        : null,


          ),


        );


      },


    );


  }





  Widget _buildSentInvitations() {


    final pendingInvitations = _sent.where((i) => i.status == 'pending').toList();


    final otherInvitations = _sent.where((i) => i.status != 'pending').toList();





    if (_sent.isEmpty) {


      return _buildEmptyState(


        'Aucune invitation envoyée',


        'Les invitations que vous envoyez apparaîtront ici',


        Icons.send_outlined,


      );


    }





    return ListView(


      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),


      children: [


        if (pendingInvitations.isNotEmpty) ...[


          Padding(


            padding: EdgeInsets.symmetric(vertical: 12),


            child: Text(


              'En attente de réponse',


              style: TextStyle(


                fontSize: 16,


                fontWeight: FontWeight.bold,


                color: AppColors.primaryDark,


              ),


            ),


          ),


          ...pendingInvitations.map(_buildSentInvitationCard),


        ],


        if (otherInvitations.isNotEmpty) ...[


          Padding(


            padding: EdgeInsets.only(top: 24, bottom: 12),


            child: Text(


              'Historique',


              style: TextStyle(


                fontSize: 16,


                fontWeight: FontWeight.bold,


                color: AppColors.primaryDark,


              ),


            ),


          ),


          ...otherInvitations.map(_buildSentInvitationCard),


        ],


      ],


    );


  }





  Widget _buildSentInvitationCard(Invitation invitation) {


    final name = '${invitation.toUser.firstName} ${invitation.toUser.lastName}'.trim();


    final status = invitation.status;


    


    Color statusColor;


    IconData statusIcon;


    String statusText;


    


    switch (status) {


      case 'pending':


        statusColor = Color(0xFFFF9800);


        statusIcon = Icons.pending;


        statusText = 'En attente';


      case 'accepted':


        statusColor = Colors.green;


        statusIcon = Icons.check_circle;


        statusText = 'Acceptée';


      case 'rejected':


        statusColor = Colors.red;


        statusIcon = Icons.cancel;


        statusText = 'Refusée';


      case 'canceled':


        statusColor = Colors.grey;


        statusIcon = Icons.cancel;


        statusText = 'Annulée';


      default:


        statusColor = Colors.grey;


        statusIcon = Icons.help;


        statusText = 'Inconnu';


    }





    return Container(


      margin: EdgeInsets.only(bottom: 12),


      decoration: BoxDecoration(


        color: Colors.white,


        borderRadius: BorderRadius.circular(16),


        boxShadow: [


          BoxShadow(


            color: AppColors.primary.withOpacity(0.1),


            blurRadius: 8,


            offset: Offset(0, 2),


          ),


        ],


      ),


      child: ListTile(


        contentPadding: EdgeInsets.all(16),


        leading: _buildUserAvatar(invitation.toUser.firstName, size: 45),


        title: Text(


          name.isNotEmpty ? name : 'Utilisateur',


          style: TextStyle(


            fontWeight: FontWeight.bold,


            fontSize: 15,


          ),


        ),


        subtitle: Column(


          crossAxisAlignment: CrossAxisAlignment.start,


          children: [


            SizedBox(height: 6),


            Container(


              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),


              decoration: BoxDecoration(


                color: statusColor.withOpacity(0.1),


                borderRadius: BorderRadius.circular(12),


                border: Border.all(color: statusColor.withOpacity(0.3)),


              ),


              child: Row(


                mainAxisSize: MainAxisSize.min,


                children: [


                  Icon(statusIcon, size: 12, color: statusColor),


                  SizedBox(width: 4),


                  Text(


                    statusText,


                    style: TextStyle(


                      fontSize: 11,


                      color: statusColor,


                      fontWeight: FontWeight.w500,


                    ),


                  ),


                ],


              ),


            ),


          ],


        ),


        trailing: status == 'pending'


            ? _buildActionButton(


                icon: Icons.close,


                color: Colors.red,


                onPressed: () => _cancelInvitation(invitation.toUser.id),


                tooltip: 'Annuler',


                size: 20,


              )


            : null,


      ),


    );


  }





  Widget _buildUsersList() {


    final users = _filteredUsers;


    if (_users.isEmpty) {


      return _buildEmptyState(


        'Aucun utilisateur',


        'Tous les utilisateurs de l\'application apparaîtront ici',


        Icons.people_outline,


      );


    }





    if (users.isEmpty) {


      return _buildEmptyState(


        "Aucun résultat",


        "Aucun utilisateur ne correspond à votre recherche",


        Icons.search_off,


      );


    }





    return ListView.separated(


      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),


      itemCount: users.length,


      separatorBuilder: (context, index) => SizedBox(height: 12),


      itemBuilder: (context, index) {


        final user = users[index];


        final name = '${user.firstName} ${user.lastName}'.trim();


        final hasPending = _hasPendingInvitation(user.id);


        final isInvited = _sent.any((i) => i.toUser.id == user.id && i.status == 'accepted');





        return Container(


          decoration: BoxDecoration(


            color: Colors.white,


            borderRadius: BorderRadius.circular(16),


            boxShadow: [


              BoxShadow(


                color: AppColors.primary.withOpacity(0.1),


                blurRadius: 10,


                offset: Offset(0, 4),


              ),


            ],


          ),


          child: ListTile(


            contentPadding: EdgeInsets.all(16),


            leading: _buildUserAvatar(user.firstName),


            title: Text(


              name.isNotEmpty ? name : 'Utilisateur',


              style: TextStyle(


                fontWeight: FontWeight.bold,


                fontSize: 16,


                color: AppColors.primaryDark,


              ),


            ),


            subtitle: Column(


              crossAxisAlignment: CrossAxisAlignment.start,


              children: [


                Text(


                  user.email,


                  style: TextStyle(


                    color: Color(0xFF4A148C).withOpacity(0.8),


                    fontSize: 14,


                  ),


                ),


                SizedBox(height: 8),


                if (hasPending)


                  _buildStatusBadge('Invitation envoyée', Icons.send, Color(0xFFFF9800))


                else if (isInvited)


                  _buildStatusBadge('Déjà connecté', Icons.people, Colors.green)


                else


                  _buildStatusBadge('Disponible', Icons.person_add, Color(0xFF2196F3)),


              ],


            ),


            trailing: Row(


              mainAxisSize: MainAxisSize.min,


              children: [


                if (hasPending)


                  _buildCustomButton(


                    text: 'Annuler',


                    color: Colors.red,


                    onPressed: () => _cancelInvitation(user.id),


                    icon: Icons.close,


                  )


                else if (!isInvited)


                  _buildCustomButton(


                    text: 'Inviter',


                    color: AppColors.primary,


                    onPressed: () => _sendInvitation(user.id, user.firstName),


                    icon: Icons.send,


                  )


                else


                  _buildCustomButton(


                    text: 'Déjà ami',


                    color: Colors.green,


                    onPressed: null,


                    icon: Icons.check,


                  ),


              ],


            ),


          ),


        );


      },


    );


  }





  Widget _buildStatusBadge(String text, IconData icon, Color color) {


    return Container(


      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),


      decoration: BoxDecoration(


        color: color.withOpacity(0.1),


        borderRadius: BorderRadius.circular(12),


      ),


      child: Row(


        mainAxisSize: MainAxisSize.min,


        children: [


          Icon(icon, size: 12, color: color),


          SizedBox(width: 4),


          Flexible(


            child: Text(


              text,


              maxLines: 1,


              overflow: TextOverflow.ellipsis,


              style: TextStyle(


                fontSize: 11,


                color: color,


                fontWeight: FontWeight.w500,


              ),


            ),


          ),


        ],


      ),


    );


  }





  Widget _buildCustomButton({


    required String text,


    required Color color,


    required VoidCallback? onPressed,


    required IconData icon,


  }) {


    return Container(


      decoration: BoxDecoration(


        color: onPressed != null ? color : color.withOpacity(0.3),


        borderRadius: BorderRadius.circular(20),


      ),


      child: Material(


        color: Colors.transparent,


        child: InkWell(


          onTap: onPressed,


          borderRadius: BorderRadius.circular(20),


          child: Padding(


            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),


            child: Row(


              mainAxisSize: MainAxisSize.min,


              children: [


                Icon(icon, size: 14, color: Colors.white),


                SizedBox(width: 6),


                Text(


                  text,


                  style: TextStyle(


                    color: Colors.white,


                    fontSize: 12,


                    fontWeight: FontWeight.w500,


                  ),


                ),


              ],


            ),


          ),


        ),


      ),


    );


  }





  Widget _buildActionButton({


    required IconData icon,


    required Color color,


    required VoidCallback onPressed,


    required String tooltip,


    double size = 24,


  }) {


    return Container(


      decoration: BoxDecoration(


        color: color.withOpacity(0.1),


        shape: BoxShape.circle,


      ),


      child: IconButton(


        icon: Icon(icon, color: color, size: size),


        onPressed: onPressed,


        tooltip: tooltip,


        padding: EdgeInsets.all(8),


        constraints: BoxConstraints(),


      ),


    );


  }





  Widget _buildModernTabButton(int index) {


    final isSelected = _selectedTab == index;


    final icon = _tabIcons[index];


    final tooltip = _tabTooltips[index];


    


    return Expanded(


      child: Tooltip(


        message: tooltip,


        waitDuration: Duration(milliseconds: 500),


        showDuration: Duration(seconds: 2),


        preferBelow: false,


        decoration: BoxDecoration(


          color: Colors.black87,


          borderRadius: BorderRadius.circular(8),


        ),


        textStyle: TextStyle(


          color: Colors.white,


          fontSize: 12,


          fontWeight: FontWeight.w500,


        ),


        child: Material(


          color: Colors.transparent,


          child: InkWell(


            onTap: () => setState(() => _selectedTab = index),


            onHover: (hovering) {},


            borderRadius: BorderRadius.circular(12),


            child: Container(


              padding: EdgeInsets.symmetric(vertical: 16),


              decoration: BoxDecoration(


                color: isSelected 


                  ? AppColors.primary.withOpacity(0.1)


                  : Colors.transparent,


                borderRadius: BorderRadius.circular(12),


              ),


              child: Stack(


                alignment: Alignment.center,


                children: [


                  // Effet de halo pour l'onglet sélectionné


                  if (isSelected)


                    Container(


                      width: 50,


                      height: 50,


                      decoration: BoxDecoration(


                        shape: BoxShape.circle,


                        gradient: RadialGradient(


                          colors: [


                            AppColors.primary.withOpacity(0.2),


                            Colors.transparent,


                          ],


                          stops: [0.1, 1.0],


                        ),


                      ),


                    ),


                  


                  Column(


                    mainAxisSize: MainAxisSize.min,


                    children: [


                      // Icône avec effet moderne


                      Container(


                        width: 40,


                        height: 40,


                        decoration: BoxDecoration(


                          color: isSelected 


                            ? AppColors.primary 


                            : AppColors.primaryDarker.withOpacity(0.1),


                          shape: BoxShape.circle,


                          boxShadow: isSelected


                            ? [


                                BoxShadow(


                                  color: AppColors.primary.withOpacity(0.4),


                                  blurRadius: 8,


                                  spreadRadius: 2,


                                ),


                              ]


                            : null,


                        ),


                        child: Icon(


                          icon,


                          color: isSelected ? Colors.white : AppColors.primaryDarker,


                          size: 22,


                        ),


                      ),


                      


                      SizedBox(height: 8),


                      


                      // Indicateur de sélection (petit point)


                      AnimatedContainer(


                        duration: Duration(milliseconds: 300),


                        width: isSelected ? 24 : 0,


                        height: 3,


                        decoration: BoxDecoration(


                          color: AppColors.primary,


                          borderRadius: BorderRadius.circular(1.5),


                          boxShadow: isSelected


                            ? [


                                BoxShadow(


                                  color: AppColors.primary.withOpacity(0.5),


                                  blurRadius: 4,


                                  spreadRadius: 1,


                                ),


                              ]


                            : null,


                        ),


                      ),


                      


                      // Texte caché (visible seulement au survol via tooltip)


                      Container(


                        height: 0,


                        width: 0,


                        child: Text(


                          _tabLabels[index],


                          style: TextStyle(fontSize: 0),


                        ),


                      ),


                    ],


                  ),


                  


                  // Effet de pulse pour l'onglet actif


                  if (isSelected)


                    Positioned.fill(


                      child: IgnorePointer(


                        child: AnimatedOpacity(


                          opacity: 0.3,


                          duration: Duration(milliseconds: 500),


                          child: Container(


                            decoration: BoxDecoration(


                              shape: BoxShape.circle,


                              gradient: RadialGradient(


                                colors: [


                                  AppColors.primary.withOpacity(0.1),


                                  Colors.transparent,


                                ],


                              ),


                            ),


                          ),


                        ),


                      ),


                    ),


                ],


              ),


            ),


          ),


        ),


      ),


    );


  }





  Widget _buildTabIndicator() {


    return AnimatedContainer(


      duration: Duration(milliseconds: 300),


      height: 3,


      width: MediaQuery.of(context).size.width / _tabCount,


      margin: EdgeInsets.only(left: _selectedTab * (MediaQuery.of(context).size.width / _tabCount)),


      decoration: BoxDecoration(


        color: AppColors.primary,


        borderRadius: BorderRadius.vertical(top: Radius.circular(1.5)),


        boxShadow: [


          BoxShadow(


            color: AppColors.primary.withOpacity(0.5),


            blurRadius: 8,


            spreadRadius: 1,


          ),


        ],


      ),


      curve: Curves.easeInOut,


    );


  }

  Widget _buildFooterNavBar() {
    return AnimatedContainer(
      duration: Duration(milliseconds: 300),
      height: 80,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.25),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.1),
            blurRadius: 20,
            spreadRadius: 5,
          ),
        ],
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (int i = 0; i < _tabCount; i++) _buildFooterItem(i),
        ],
      ),
    );
  }

  Widget _buildFooterItem(int index) {
    final isSelected = _selectedTab == index;
    final icon = _tabIcons[index];
    final label = _tabLabels[index];

    return GestureDetector(
      onTap: () => setState(() => _selectedTab = index),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 300),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary.withOpacity(0.1) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: Duration(milliseconds: 300),
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : Colors.white.withOpacity(0.35),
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
              child: Icon(
                icon,
                color: Colors.white,
                size: 20,
              ),
            ),
            SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? AppColors.primary : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }





  Widget _buildScoresList() {


    if (_matches.isEmpty) {


      return _buildEmptyState(


        'Aucun score',


        'Les scores de compatibilité apparaîtront ici',


        Icons.assessment_outlined,


      );


    }





    return ListView.separated(


      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),


      itemCount: _matches.length,


      separatorBuilder: (context, index) => SizedBox(height: 12),


      itemBuilder: (context, index) {


        final match = _matches[index];


        final partner = match.partner;


        final name = '${partner.firstName} ${partner.lastName}'.trim();


        final score = match.scoreGlobal;


        final isScored = match.status == 'scored' && score != null;





        return Container(


          decoration: BoxDecoration(


            color: Colors.white,


            borderRadius: BorderRadius.circular(16),


            boxShadow: [


              BoxShadow(


                color: AppColors.primary.withOpacity(0.1),


                blurRadius: 8,


                offset: Offset(0, 2),


              ),


            ],


          ),


          child: ListTile(


            contentPadding: EdgeInsets.all(16),


            leading: _buildUserAvatar(partner.firstName, size: 45),


            title: Text(


              name.isNotEmpty ? name : 'Utilisateur',


              style: TextStyle(


                fontWeight: FontWeight.bold,


                fontSize: 15,


              ),


            ),


            subtitle: Column(


              crossAxisAlignment: CrossAxisAlignment.start,


              children: [


                SizedBox(height: 6),


                if (isScored)


                  _buildStatusBadge('Score global: ${score!.toStringAsFixed(1)}%', Icons.favorite, Colors.green)


                else


                  _buildStatusBadge('En attente de réponses', Icons.pending, Color(0xFFFF9800)),


              ],


            ),


          ),


        );


      },


    );


  }





  @override


  Widget build(BuildContext context) {


    if (_loading) {


      return _buildLoadingScreen();


    }





    return Scaffold(


      backgroundColor: Theme.of(context).scaffoldBackgroundColor,


      appBar: AppBar(


        automaticallyImplyLeading: false,


        // title: Text(


        //   'Invitations',


        //   style: TextStyle(


        //     fontWeight: FontWeight.bold,


        //     color: AppColors.primaryDark,


        //   ),


        // ),


        // centerTitle: true,


        // backgroundColor: Colors.white,


        // elevation: 0,


        // leading: IconButton(


        //   icon: Icon(Icons.arrow_back, color: AppColors.primaryDark),


        //   onPressed: () => Navigator.pop(context),


        // ),


        // actions: [


        //   IconButton(


        //     icon: Icon(Icons.refresh, color: AppColors.primaryDark),


        //     onPressed: _loadData,


        //     tooltip: 'Actualiser',


        //   ),


        // ],


      ),


      body: RefreshIndicator(


        onRefresh: _loadData,


        backgroundColor: Colors.white,


        color: AppColors.primary,


        child: IndexedStack(


          index: _selectedTab,


          children: [

            _buildReceivedInvitations(),

            _buildSentInvitations(),

            if (widget.showUsersTab) _buildUsersList(),


          ],


        ),


      ),


      floatingActionButton: widget.showUsersTab && _selectedTab == 2


          ? FloatingActionButton.extended(


              onPressed: _openSearch,


              backgroundColor: AppColors.primary,


              foregroundColor: Colors.white,


              icon: Icon(Icons.search),


              label: Text('Rechercher'),


              shape: RoundedRectangleBorder(


                borderRadius: BorderRadius.circular(50),


              ),


              elevation: 4,


            )


          : null,

      bottomNavigationBar: SafeArea(
        top: false,
        child: _buildFooterNavBar(),
      ),


    );


  }


}
