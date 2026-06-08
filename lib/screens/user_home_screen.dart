import 'dart:async';

import 'package:flutter/material.dart';

import 'profile_screen.dart';

import 'invitations_screen.dart';

import 'settings_screen.dart';

import 'discussion_screen.dart';
import '../services/user_service.dart';

class UserHomeScreen extends StatefulWidget {
  final int initialIndex;

  UserHomeScreen({super.key, this.initialIndex = 0});

  @override
  State<UserHomeScreen> createState() => _UserHomeScreenState();
}

class _UserHomeScreenState extends State<UserHomeScreen> {
  late int _currentIndex;

  int _pendingInvitations = 0;
  int _unreadChatCount = 0;
  StreamSubscription<int>? _unreadChatSub;

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pages = [
      ProfileScreen(),
      InvitationsScreen(
        onPendingChanged: (count) {
          if (mounted) {
            setState(() => _pendingInvitations = count);
          }
        },
      ),
      SettingsScreen(),
      DiscussionScreen(),
    ];
    _bindUnreadChats();
  }

  @override
  void dispose() {
    _unreadChatSub?.cancel();
    super.dispose();
  }

  void _bindUnreadChats() {
    _unreadChatSub?.cancel();
    _unreadChatSub = UserService.watchUnreadMessagesCountFromApi().listen((
      count,
    ) {
      if (!mounted) return;
      setState(() => _unreadChatCount = count);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final invitationIcon = Stack(
      children: [
        Icon(Icons.mail_outline),
        if (_pendingInvitations > 0)
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(10),
              ),
              constraints: BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                '$_pendingInvitations',
                style: TextStyle(color: Colors.white, fontSize: 10),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );

    final discussionIcon = Stack(
      children: [
        Icon(Icons.chat),
        if (_unreadChatCount > 0)
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(10),
              ),
              constraints: BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                _unreadChatCount > 99 ? '99+' : '$_unreadChatCount',
                style: TextStyle(color: Colors.white, fontSize: 10),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        items: [
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profil'),
          BottomNavigationBarItem(icon: invitationIcon, label: 'Invitations'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Parametres'),
          BottomNavigationBarItem(icon: discussionIcon, label: 'Discussion'),
        ],
      ),
    );
  }
}
