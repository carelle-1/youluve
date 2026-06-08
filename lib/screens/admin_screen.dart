// / lib/screens/admin_screen.dart

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../services/auth_service.dart';

import '../services/questionnaire_service.dart';

import '../services/user_service.dart';
import '../services/firestore_social_service.dart';

import '../models/questionnaire.dart';

import '../models/social.dart';

import '../widgets/admin_dashboard.dart';

import '../widgets/questionnaire_list.dart';

import '../widgets/questionnaire_form.dart';

import '../widgets/question_editor.dart';

class _AdminNavItem {
  final IconData icon;
  final String label;

  const _AdminNavItem({required this.icon, required this.label});
}

class AdminScreen extends StatefulWidget {
  AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _selectedIndex = 0;
  bool _savingQuestionnaire = false;
  bool _loggingOut = false;

  Questionnaire? _selectedQuestionnaire;

  List<Questionnaire> _questionnaires = const [];

  final List<Widget> _adminPages = [];
  final List<_AdminNavItem> _navItems = const [
    _AdminNavItem(icon: Icons.dashboard, label: 'Tableau de bord'),
    _AdminNavItem(icon: Icons.assignment, label: 'Questionnaires'),
    _AdminNavItem(icon: Icons.people, label: 'Utilisateurs'),
    _AdminNavItem(icon: Icons.add_circle, label: 'Nouveau'),
    _AdminNavItem(icon: Icons.question_answer, label: 'Questions'),
    _AdminNavItem(icon: Icons.verified_user, label: 'Verifs'),
    _AdminNavItem(icon: Icons.psychology_alt, label: 'Ma personnalite'),
    _AdminNavItem(icon: Icons.info_outline, label: 'Infos'),
  ];

  @override
  void initState() {
    super.initState();

    _adminPages.addAll([
      AdminDashboard(
        onManageQuestionnaires: () => _onItemTapped(1),

        onManageUsers: () => _onItemTapped(2),

        onViewAnalytics: () => _showComingSoon(),

        onSettings: () => _showComingSoon(),

        onManageInfos: () => _onItemTapped(7),
      ),

      QuestionnaireList(
        questionnaires: _questionnaires,

        onRefresh: _loadQuestionnaires,

        onEdit: _editQuestionnaire,

        onDelete: _deleteQuestionnaire,

        onAdd: () => _addQuestionnaire(),

        onSelect: (questionnaire) => _viewQuestions(questionnaire),
      ),

      _AdminUsersPage(),

      Container(), // Placeholder pour questionnaire form

      Container(), // Placeholder pour question editor

      _AdminVerificationRequestsPage(),

      _AdminPersonalityTemplatePage(),

      _AdminInfosPage(),
    ]);

    _loadQuestionnaires();
  }

  void _showComingSoon() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Cette fonctionnalité arrive bientôt !'),

        backgroundColor: Colors.blue,
      ),
    );
  }

  void _rebuildQuestionnaireListPage() {
    _adminPages[1] = QuestionnaireList(
      questionnaires: _questionnaires,
      onRefresh: _loadQuestionnaires,
      onEdit: _editQuestionnaire,
      onDelete: _deleteQuestionnaire,
      onAdd: () => _addQuestionnaire(),
      onSelect: (questionnaire) => _viewQuestions(questionnaire),
    );
  }

  List<Questionnaire> _upsertQuestionnaireLocally(
    List<Questionnaire> source,
    Questionnaire incoming,
  ) {
    final next = List<Questionnaire>.from(source);
    final idx = next.indexWhere((q) => q.id == incoming.id);
    if (idx >= 0) {
      next[idx] = incoming;
    } else {
      // Place le nouveau questionnaire en haut pour visibilité immédiate.
      next.insert(0, incoming);
    }
    return List<Questionnaire>.unmodifiable(next);
  }

  Future<void> _loadQuestionnaires() async {
    try {
      final questionnaires = await QuestionnaireService.getQuestionnaires();

      setState(() {
        _questionnaires = List<Questionnaire>.unmodifiable(questionnaires);
        _rebuildQuestionnaireListPage();
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _editQuestionnaire(Questionnaire questionnaire) {
    setState(() {
      _selectedQuestionnaire = questionnaire;

      _adminPages[3] = QuestionnaireForm(
        questionnaire: questionnaire,
        isSaving: _savingQuestionnaire,

        onSave: _saveQuestionnaire,

        onCancel: () => _onItemTapped(1),
      );

      _selectedIndex = 3;
    });
  }

  void _addQuestionnaire() {
    setState(() {
      _selectedQuestionnaire = null;

      _adminPages[3] = QuestionnaireForm(
        questionnaire: null,
        isSaving: _savingQuestionnaire,

        onSave: _saveQuestionnaire,

        onCancel: () => _onItemTapped(1),
      );

      _selectedIndex = 3;
    });
  }

  void _viewQuestions(Questionnaire questionnaire) {
    setState(() {
      _selectedQuestionnaire = questionnaire;

      _adminPages[4] = QuestionEditor(
        questionnaire: questionnaire,

        onSave: _loadQuestionnaires,

        onBack: () => _onItemTapped(1),
      );

      _selectedIndex = 4;
    });
  }

  Future<void> _saveQuestionnaire(Questionnaire questionnaire) async {
    if (_savingQuestionnaire) return;
    setState(() => _savingQuestionnaire = true);

    try {
      final Questionnaire saved;
      if (questionnaire.id.isEmpty) {
        saved = await QuestionnaireService.createQuestionnaire(questionnaire);
      } else {
        saved = await QuestionnaireService.updateQuestionnaire(questionnaire);
      }

      if (mounted) {
        setState(() {
          _questionnaires = _upsertQuestionnaireLocally(_questionnaires, saved);
          _rebuildQuestionnaireListPage();
          _selectedIndex = 1;
          _savingQuestionnaire = false;
        });
      }
      // Synchronisation en arrière-plan (n'empêche plus l'utilisateur de voir le résultat).
      unawaited(_loadQuestionnaires());

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Questionnaire enregistré avec succès !'),

          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted && _savingQuestionnaire) {
        setState(() => _savingQuestionnaire = false);
      }
    }
  }

  Future<void> _deleteQuestionnaire(String id) async {
    final confirmed = await showDialog(
      context: context,

      builder: (context) => AlertDialog(
        title: Text('Confirmer la suppression'),

        content: Text('Êtes-vous sûr de vouloir supprimer ce questionnaire ?'),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),

            child: Text('Annuler'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(context, true),

            child: Text('Supprimer', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await QuestionnaireService.deleteQuestionnaire(id);

        if (mounted) {
          setState(() {
            _questionnaires = List<Questionnaire>.unmodifiable(
              _questionnaires.where((q) => q.id != id),
            );
            _rebuildQuestionnaireListPage();
          });
        }
        unawaited(_loadQuestionnaires());

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Questionnaire supprimé avec succès !'),

            backgroundColor: Colors.green,
          ),
        );
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;

      if (index == 4 && _selectedQuestionnaire == null) {
        _adminPages[4] = _SelectQuestionnairePlaceholder(
          onGoToQuestionnaires: () => _onItemTapped(1),
        );
      }
    });
    if (index == 1) {
      unawaited(_loadQuestionnaires());
    }
  }

  List<BottomNavigationBarItem> _buildBottomNavItems() {
    return _navItems
        .map(
          (item) =>
              BottomNavigationBarItem(icon: Icon(item.icon), label: item.label),
        )
        .toList();
  }

  List<NavigationRailDestination> _buildRailDestinations() {
    return _navItems
        .map(
          (item) => NavigationRailDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.icon),
            label: Text(item.label),
          ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 980;
    final isExtraWide = screenWidth >= 1280;
    final mainContent = IndexedStack(
      index: _selectedIndex,
      children: _adminPages,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('Administration LoveCheck'),
        backgroundColor: Colors.red,
        actions: [
          IconButton(
            icon: _loggingOut
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Icon(Icons.logout),
            onPressed: () async {
              if (_loggingOut) return;
              setState(() => _loggingOut = true);
              try {
                await AuthService.logout();
                if (!mounted) return;
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/',
                  (route) => false,
                );
              } finally {
                if (mounted) {
                  setState(() => _loggingOut = false);
                }
              }
            },
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                Container(
                  width: isExtraWide ? 290 : 104,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 10,
                        offset: Offset(2, 0),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(12, 14, 12, 10),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: Colors.red.shade100,
                                child: Icon(
                                  Icons.admin_panel_settings_rounded,
                                  color: Colors.red.shade700,
                                ),
                              ),
                              if (isExtraWide) ...[
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Admin',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          child: NavigationRail(
                            selectedIndex: _selectedIndex,
                            onDestinationSelected: _onItemTapped,
                            extended: isExtraWide,
                            backgroundColor: Colors.white,
                            selectedIconTheme: IconThemeData(
                              color: Colors.red.shade700,
                            ),
                            selectedLabelTextStyle: TextStyle(
                              color: Colors.red.shade700,
                              fontWeight: FontWeight.w700,
                            ),
                            unselectedIconTheme: const IconThemeData(
                              color: Colors.black54,
                            ),
                            unselectedLabelTextStyle: const TextStyle(
                              color: Colors.black54,
                            ),
                            destinations: _buildRailDestinations(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        elevation: 0,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: Colors.black.withOpacity(0.06),
                          ),
                        ),
                        child: mainContent,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : mainContent,
      bottomNavigationBar: isWide
          ? null
          : BottomNavigationBar(
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.white,
              elevation: 10,
              currentIndex: _selectedIndex,
              selectedItemColor: Colors.red.shade700,
              selectedIconTheme: IconThemeData(color: Colors.red.shade700),
              selectedLabelStyle: TextStyle(fontWeight: FontWeight.w700),
              unselectedItemColor: Colors.black54,
              unselectedIconTheme: IconThemeData(color: Colors.black54),
              onTap: _onItemTapped,
              items: _buildBottomNavItems(),
            ),
    );
  }
}

class _AdminInfosPage extends StatefulWidget {
  @override
  State<_AdminInfosPage> createState() => _AdminInfosPageState();
}

class _AdminPersonalityTemplatePage extends StatefulWidget {
  @override
  State<_AdminPersonalityTemplatePage> createState() =>
      _AdminPersonalityTemplatePageState();
}

class _AdminPersonalityTemplatePageState
    extends State<_AdminPersonalityTemplatePage> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _linesCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadTemplate();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _linesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTemplate() async {
    if (mounted) {
      setState(() => _loading = true);
    }
    try {
      final data = await UserService.getPersonalityTemplate();
      final lines = (data['lines'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();
      if (!mounted) return;
      setState(() {
        _titleCtrl.text = (data['title'] ?? '').toString();
        _linesCtrl.text = lines.join('\n');
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _saveTemplate() async {
    if (_saving) return;
    final lines = _linesCtrl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ajoutez au moins une phrase.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await UserService.savePersonalityTemplate(
        title: _titleCtrl.text.trim(),
        lines: lines,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Template "Ma personnalite" enregistre.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  String _previewWithExample(String line) {
    final samples = <int, String>{
      1: 'Alice',
      2: 'voyager',
      3: 'la fidelite',
      4: 'discuter calmement',
    };
    return line.replaceAllMapped(RegExp(r'\((\d+)\)'), (match) {
      final index = int.tryParse(match.group(1) ?? '');
      if (index == null) return match.group(0) ?? '';
      return samples[index] ?? '...';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: CircularProgressIndicator());
    }

    final previewLines = _linesCtrl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map(_previewWithExample)
        .toList();

    return RefreshIndicator(
      onRefresh: _loadTemplate,
      child: ListView(
        padding: EdgeInsets.all(12),
        children: [
          Container(
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.blue.shade100),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Configuration de Ma personnalite',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 8),
                Text(
                  'Ecrivez une phrase par ligne. Utilisez (1), (2), (3)... pour inserer la reponse utilisateur de la question numero 1, 2, 3, etc.',
                  style: TextStyle(color: Colors.black87, height: 1.4),
                ),
              ],
            ),
          ),
          SizedBox(height: 12),
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: 'Titre (optionnel)',
              prefixIcon: Icon(Icons.title),
              border: OutlineInputBorder(),
            ),
          ),
          SizedBox(height: 12),
          TextField(
            controller: _linesCtrl,
            minLines: 8,
            maxLines: 16,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              alignLabelWithHint: true,
              labelText: 'Phrases a afficher (1 ligne = 1 phrase)',
              hintText:
                  'Exemple: Vous vous appelez (1)\nExemple: Votre passion principale est (2)',
              border: OutlineInputBorder(),
            ),
          ),
          SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _loadTemplate,
                icon: Icon(Icons.refresh),
                label: Text('Recharger'),
              ),
              ElevatedButton.icon(
                onPressed: _saving ? null : _saveTemplate,
                icon: _saving
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      )
                    : Icon(Icons.save),
                label: Text('Enregistrer'),
              ),
            ],
          ),
          SizedBox(height: 16),
          Text(
            'Apercu (avec exemples)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 8),
          Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: previewLines.isEmpty
                ? Text(
                    'Aucune phrase pour le moment.',
                    style: TextStyle(color: Colors.black54),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: previewLines
                        .map(
                          (line) => Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: Text(
                              '- $line',
                              style: TextStyle(color: Colors.black87),
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _AdminVerificationRequestsPage extends StatefulWidget {
  @override
  State<_AdminVerificationRequestsPage> createState() =>
      _AdminVerificationRequestsPageState();
}

class _AdminVerificationRequestsPageState
    extends State<_AdminVerificationRequestsPage> {
  bool _showReviewed = false;

  String _formatDate(dynamic value) {
    DateTime? date;
    if (value is Timestamp) {
      date = value.toDate();
    } else if (value is DateTime) {
      date = value;
    } else {
      date = DateTime.tryParse(value?.toString() ?? '');
    }
    if (date == null) return '-';
    final d = '${date.day}'.padLeft(2, '0');
    final m = '${date.month}'.padLeft(2, '0');
    final y = '${date.year}';
    final hh = '${date.hour}'.padLeft(2, '0');
    final mm = '${date.minute}'.padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  Future<void> _showRequestDetails(Map<String, dynamic> request) async {
    final declaredFullName = (request['verification_full_name'] ?? '')
        .toString()
        .trim();
    final fullName = declaredFullName.isNotEmpty
        ? declaredFullName
        : '${request['first_name'] ?? ''} ${request['last_name'] ?? ''}'.trim();
    final profileImage = (request['profile_image_url'] ?? '').toString();
    final front = (request['id_card_front'] ?? '').toString();
    final back = (request['id_card_back'] ?? '').toString();
    final selfie =
        (request['selfie_verification'] ?? request['verification_selfie'] ?? '')
            .toString();
    final video = (request['verification_liveness_video'] ?? '').toString();
    final actions =
        (request['verification_actions'] as List?)?.map((e) => '$e').toList() ??
        const <String>[];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        var processing = false;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> handleDecision({required bool approve}) async {
              if (processing) return;
              String? reason;
              if (!approve) {
                reason = await _askRejectReason();
                if (reason == null) return;
              }

              setSheetState(() => processing = true);
              try {
                await UserService.reviewVerificationRequest(
                  userUid: request['uid'].toString(),
                  approve: approve,
                  reason: reason,
                );
                if (!mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      approve
                          ? 'Verification acceptee. Badge bleu active.'
                          : 'Verification refusee.',
                    ),
                    backgroundColor: approve ? Colors.green : Colors.orange,
                  ),
                );
              } catch (e) {
                if (!mounted) return;
                setSheetState(() => processing = false);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text('Erreur: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }

            return SafeArea(
              child: Container(
                height: MediaQuery.of(context).size.height * 0.9,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    SizedBox(height: 10),
                    Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundImage: profileImage.isNotEmpty
                                ? NetworkImage(profileImage)
                                : null,
                            child: profileImage.isEmpty
                                ? Text(
                                    fullName.isNotEmpty
                                        ? fullName[0].toUpperCase()
                                        : '?',
                                  )
                                : null,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  fullName.isNotEmpty
                                      ? fullName
                                      : 'Utilisateur',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  (request['email'] ?? '').toString(),
                                  style: TextStyle(color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                        children: [
                          _buildMetaTile(
                            icon: Icons.schedule,
                            label: 'Demande envoyee',
                            value: _formatDate(
                              request['verification_requested_at'],
                            ),
                          ),
                          _buildMetaTile(
                            icon: Icons.person,
                            label: 'Nom complet saisi',
                            value: fullName.isNotEmpty ? fullName : '-',
                          ),
                          _buildMetaTile(
                            icon: Icons.flag,
                            label: 'Statut',
                            value: (request['verification_status'] ?? '')
                                .toString(),
                          ),
                          if (actions.isNotEmpty)
                            _buildMetaTile(
                              icon: Icons.rule,
                              label: 'Actions liveness',
                              value: actions.join(', '),
                            ),
                          SizedBox(height: 14),
                          _buildSectionTitle('Carte nationale (recto/verso)'),
                          SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _VerificationImageCard(
                                  label: 'Recto',
                                  imageUrl: front,
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: _VerificationImageCard(
                                  label: 'Verso',
                                  imageUrl: back,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 14),
                          _buildSectionTitle('Selfie'),
                          SizedBox(height: 8),
                          _VerificationImageCard(
                            label: 'Selfie',
                            imageUrl: selfie,
                            height: 200,
                          ),
                          SizedBox(height: 14),
                          _buildSectionTitle('Video de preuve'),
                          SizedBox(height: 8),
                          _VerificationVideoCard(videoUrl: video),
                        ],
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.07),
                            blurRadius: 12,
                            offset: Offset(0, -2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: processing
                                  ? null
                                  : () => handleDecision(approve: false),
                              icon: Icon(Icons.close),
                              label: Text('Refuser'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red,
                                side: BorderSide(color: Colors.red),
                                padding: EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: processing
                                  ? null
                                  : () => handleDecision(approve: true),
                              icon: processing
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    )
                                  : Icon(Icons.check),
                              label: Text('Accepter'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.symmetric(vertical: 12),
                              ),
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

  Future<String?> _askRejectReason() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Motif du refus'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: 'Ex: photo floue, document incomplet...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Valider'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    return controller.text.trim();
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
  }

  Widget _buildMetaTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: Colors.black54),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label: $value',
              style: TextStyle(color: Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final statuses = _showReviewed
        ? const <String>['pending', 'approved', 'rejected']
        : const <String>['pending'];

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 360;
              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Demandes de verification',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: Text('Afficher traitees'),
                        selected: _showReviewed,
                        onSelected: (value) =>
                            setState(() => _showReviewed = value),
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      'Demandes de verification',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilterChip(
                        label: Text('Afficher traitees'),
                        selected: _showReviewed,
                        onSelected: (value) =>
                            setState(() => _showReviewed = value),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: UserService.watchVerificationRequests(statuses: statuses),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Erreur de chargement des demandes: ${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              final items = snapshot.data ?? const <Map<String, dynamic>>[];
              if (items.isEmpty) {
                return Center(
                  child: Container(
                    margin: EdgeInsets.all(20),
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade100),
                    ),
                    child: Text(
                      'Aucune demande de verification pour le moment.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.separated(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 14),
                itemCount: items.length,
                separatorBuilder: (_, __) => SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final req = items[index];
                  final declaredFullName = (req['verification_full_name'] ?? '')
                      .toString()
                      .trim();
                  final name = declaredFullName.isNotEmpty
                      ? declaredFullName
                      : '${req['first_name'] ?? ''} ${req['last_name'] ?? ''}'
                            .trim();
                  final status = (req['verification_status'] ?? '').toString();
                  final chipColor = status == 'approved'
                      ? Colors.green
                      : status == 'rejected'
                      ? Colors.red
                      : Colors.orange;
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundImage:
                            (req['profile_image_url'] ?? '')
                                .toString()
                                .isNotEmpty
                            ? NetworkImage(req['profile_image_url'].toString())
                            : null,
                        child:
                            (req['profile_image_url'] ?? '')
                                .toString()
                                .isNotEmpty
                            ? null
                            : Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                              ),
                      ),
                      title: Text(name.isNotEmpty ? name : 'Utilisateur'),
                      subtitle: Text(
                        'Statut: $status\nEnvoyee le ${_formatDate(req['verification_requested_at'])}',
                      ),
                      isThreeLine: true,
                      trailing: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: chipColor.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            color: chipColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      onTap: () => _showRequestDetails(req),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _VerificationImageCard extends StatelessWidget {
  final String label;
  final String imageUrl;
  final double height;

  const _VerificationImageCard({
    required this.label,
    required this.imageUrl,
    this.height = 140,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl.isNotEmpty;
    return GestureDetector(
      onTap: hasImage
          ? () {
              showDialog<void>(
                context: context,
                builder: (context) => Dialog(
                  child: InteractiveViewer(
                    child: Image.network(imageUrl, fit: BoxFit.contain),
                  ),
                ),
              );
            }
          : null,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: hasImage
            ? ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _buildFallback(),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(color: Colors.white, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : _buildFallback(label: '$label indisponible'),
      ),
    );
  }

  Widget _buildFallback({String? label}) {
    return Center(
      child: Text(
        label ?? 'Image indisponible',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.black45),
      ),
    );
  }
}

class _VerificationVideoCard extends StatelessWidget {
  final String videoUrl;

  const _VerificationVideoCard({required this.videoUrl});

  @override
  Widget build(BuildContext context) {
    if (videoUrl.isEmpty) {
      return Container(
        height: 160,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        alignment: Alignment.center,
        child: Text(
          'Video indisponible',
          style: TextStyle(color: Colors.black45),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: _NetworkVideoPreview(url: videoUrl),
    );
  }
}

class _NetworkVideoPreview extends StatefulWidget {
  final String url;

  const _NetworkVideoPreview({required this.url});

  @override
  State<_NetworkVideoPreview> createState() => _NetworkVideoPreviewState();
}

class _NetworkVideoPreviewState extends State<_NetworkVideoPreview> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..setLooping(true);
      await _controller.initialize().timeout(Duration(seconds: 12));
      if (!mounted) return;
      setState(() => _ready = true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    if (_ready || _error == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Container(
        height: 210,
        padding: EdgeInsets.all(12),
        color: Colors.black12,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Impossible de lire la vidéo ici.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8),
            Text(
              'Ouvrez la vidéo dans le navigateur.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54),
            ),
            SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _openInBrowser,
              icon: Icon(Icons.open_in_new),
              label: Text('Ouvrir la vidéo'),
            ),
          ],
        ),
      );
    }
    if (!_ready) {
      return Container(
        height: 210,
        color: Colors.black12,
        alignment: Alignment.center,
        child: CircularProgressIndicator(),
      );
    }
    return Container(
      color: Colors.black,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: _controller.value.aspectRatio == 0
                ? 16 / 9
                : _controller.value.aspectRatio,
            child: VideoPlayer(_controller),
          ),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () {
                  if (_controller.value.isPlaying) {
                    _controller.pause();
                  } else {
                    _controller.play();
                  }
                  setState(() {});
                },
                icon: Icon(
                  _controller.value.isPlaying
                      ? Icons.pause_circle
                      : Icons.play_circle,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _AdminInfosPageState extends State<_AdminInfosPage> {
  bool _loading = true;
  List<AdminInfo> _items = [];

  @override
  void initState() {
    super.initState();
    _loadInfos();
  }

  Future<void> _loadInfos() async {
    setState(() => _loading = true);
    try {
      final infos = await FirestoreSocialService.getAdminInfos();
      if (!mounted) return;
      setState(() {
        _items = infos;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _showInfoForm({AdminInfo? info}) async {
    final isEdit = info != null;
    final titleCtrl = TextEditingController(text: info?.title ?? '');
    final contentCtrl = TextEditingController(text: info?.content ?? '');
    final durationCtrl = TextEditingController(
      text: (info != null && info.durationHours > 0)
          ? info.durationHours.toString()
          : '24',
    );
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDesktopDialog = MediaQuery.of(dialogContext).size.width >= 760;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.campaign_outlined, color: Colors.red.shade700),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEdit ? 'Modifier information' : 'Ajouter information',
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: isDesktopDialog ? 560 : null,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: 'Titre',
                        prefixIcon: Icon(Icons.title_rounded),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? 'Le titre est obligatoire.'
                          : null,
                    ),
                    SizedBox(height: 10),
                    TextFormField(
                      controller: contentCtrl,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: 'Contenu',
                        alignLabelWithHint: true,
                        prefixIcon: Padding(
                          padding: EdgeInsets.only(bottom: 72),
                          child: Icon(Icons.notes_rounded),
                        ),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? 'Le contenu est obligatoire.'
                          : null,
                    ),
                    SizedBox(height: 10),
                    TextFormField(
                      controller: durationCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Duree d affichage (heures)',
                        helperText: 'Exemple: 24 = 1 jour',
                        prefixIcon: Icon(Icons.timer_outlined),
                      ),
                      validator: (value) {
                        final parsed = int.tryParse(value?.trim() ?? '');
                        if (parsed == null || parsed <= 0) {
                          return 'La duree doit etre un nombre positif.';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('Annuler'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                if (formKey.currentState?.validate() != true) return;
                Navigator.pop(dialogContext, true);
              },
              icon: Icon(Icons.save_rounded),
              label: Text('Enregistrer'),
            ),
          ],
        );
      },
    );

    if (result != true) return;

    final title = titleCtrl.text.trim();
    final content = contentCtrl.text.trim();
    final durationHours = int.parse(durationCtrl.text.trim());

    try {
      if (isEdit) {
        await FirestoreSocialService.updateAdminInfo(
          id: info.id,
          title: title,
          content: content,
          durationHours: durationHours,
        );
      } else {
        await FirestoreSocialService.createAdminInfo(
          title: title,
          content: content,
          durationHours: durationHours,
        );
      }
      await _loadInfos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Information enregistree.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteInfo(AdminInfo info) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer information'),
        content: Text('Supprimer "${info.title}" ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Supprimer'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await FirestoreSocialService.deleteAdminInfo(info.id);
      await _loadInfos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Information supprimee.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildInfoCard(AdminInfo info) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    info.title,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') {
                      _showInfoForm(info: info);
                    } else if (value == 'delete') {
                      _deleteInfo(info);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(value: 'edit', child: Text('Modifier')),
                    PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                  ],
                ),
              ],
            ),
            SizedBox(height: 8),
            Expanded(
              child: Text(
                info.content,
                style: TextStyle(color: Colors.black87),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.timer_outlined, size: 16),
                  label: Text('${info.durationHours}h'),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.update_outlined, size: 16),
                  label: Text(
                    info.updatedAt.isNotEmpty ? info.updatedAt : info.createdAt,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Informations',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Annonces et contenus visibles dans l application.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _showInfoForm(),
                icon: Icon(Icons.add),
                label: Text('Ajouter'),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInfos,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_items.isEmpty) {
                  return ListView(
                    children: [
                      SizedBox(height: 90),
                      Icon(Icons.info_outline, size: 60, color: Colors.black38),
                      SizedBox(height: 12),
                      Center(
                        child: Text(
                          'Aucune information pour le moment.',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                    ],
                  );
                }

                if (constraints.maxWidth >= 920) {
                  return GridView.builder(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: _items.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: constraints.maxWidth >= 1300 ? 3 : 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1.55,
                    ),
                    itemBuilder: (context, index) =>
                        _buildInfoCard(_items[index]),
                  );
                }

                return ListView.separated(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => SizedBox(height: 8),
                  itemBuilder: (context, index) => SizedBox(
                    height: 180,
                    child: _buildInfoCard(_items[index]),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _AdminUsersPage extends StatefulWidget {
  _AdminUsersPage();

  @override
  State<_AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<_AdminUsersPage> {
  bool _loading = true;
  List<AdminUser> _users = [];

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);

    try {
      final users = await UserService.getAdminUsers();
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _showUserForm({AdminUser? user}) async {
    if (user != null && _isProtectedAdmin(user)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Le compte administrateur est protege: modification desactivee.',
            ),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
      return;
    }

    final emailCtrl = TextEditingController(text: user?.email ?? '');
    final firstCtrl = TextEditingController(text: user?.firstName ?? '');
    final lastCtrl = TextEditingController(text: user?.lastName ?? '');
    final phoneCtrl = TextEditingController(text: user?.phone ?? '');
    final birthCtrl = TextEditingController(text: user?.birthDate ?? '');
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    String gender = user?.gender ?? 'female';
    String role = user?.role ?? 'user';
    bool isActive = user?.isActive ?? true;
    final isEdit = user != null;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDesktopDialog = MediaQuery.of(dialogContext).size.width >= 760;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(
                    Icons.manage_accounts_rounded,
                    color: Colors.red.shade700,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isEdit ? 'Modifier utilisateur' : 'Ajouter utilisateur',
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: isDesktopDialog ? 620 : null,
                child: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextFormField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return 'Email obligatoire.';
                            if (!text.contains('@') || !text.contains('.')) {
                              return 'Email invalide.';
                            }
                            return null;
                          },
                        ),
                        SizedBox(height: 10),
                        if (isDesktopDialog)
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: firstCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Prenom',
                                    prefixIcon: Icon(Icons.person_outline),
                                  ),
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: lastCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Nom',
                                    prefixIcon: Icon(Icons.badge_outlined),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...[
                          TextFormField(
                            controller: firstCtrl,
                            decoration: InputDecoration(
                              labelText: 'Prenom',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                          ),
                          SizedBox(height: 10),
                          TextFormField(
                            controller: lastCtrl,
                            decoration: InputDecoration(
                              labelText: 'Nom',
                              prefixIcon: Icon(Icons.badge_outlined),
                            ),
                          ),
                        ],
                        SizedBox(height: 10),
                        if (isDesktopDialog)
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: phoneCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Telephone',
                                    prefixIcon: Icon(Icons.phone_outlined),
                                  ),
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: birthCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Date naissance (YYYY-MM-DD)',
                                    prefixIcon: Icon(Icons.cake_outlined),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...[
                          TextFormField(
                            controller: phoneCtrl,
                            decoration: InputDecoration(
                              labelText: 'Telephone',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                          ),
                          SizedBox(height: 10),
                          TextFormField(
                            controller: birthCtrl,
                            decoration: InputDecoration(
                              labelText: 'Date naissance (YYYY-MM-DD)',
                              prefixIcon: Icon(Icons.cake_outlined),
                            ),
                          ),
                        ],
                        SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final useRow = constraints.maxWidth >= 520;
                            final genderField = DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: gender,
                              items: [
                                DropdownMenuItem(
                                  value: 'female',
                                  child: Text('Feminin'),
                                ),
                                DropdownMenuItem(
                                  value: 'male',
                                  child: Text('Masculin'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setDialogState(() => gender = v ?? gender),
                              decoration: InputDecoration(labelText: 'Genre'),
                            );
                            final roleField = DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: role,
                              items: [
                                DropdownMenuItem(
                                  value: 'user',
                                  child: Text('Utilisateur'),
                                ),
                                DropdownMenuItem(
                                  value: 'admin',
                                  child: Text('Admin'),
                                ),
                                DropdownMenuItem(
                                  value: 'encadreur',
                                  child: Text('Encadreur'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setDialogState(() => role = v ?? role),
                              decoration: InputDecoration(labelText: 'Role'),
                            );

                            if (useRow) {
                              return Row(
                                children: [
                                  Expanded(child: genderField),
                                  SizedBox(width: 10),
                                  Expanded(child: roleField),
                                ],
                              );
                            }

                            return Column(
                              children: [
                                genderField,
                                SizedBox(height: 10),
                                roleField,
                              ],
                            );
                          },
                        ),
                        SizedBox(height: 10),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: isActive,
                          onChanged: (v) => setDialogState(() => isActive = v),
                          title: Text('Compte actif'),
                          subtitle: Text(
                            isActive
                                ? 'L utilisateur peut se connecter.'
                                : 'Acces bloque temporairement.',
                          ),
                        ),
                        SizedBox(height: 4),
                        TextFormField(
                          controller: passCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: isEdit
                                ? 'Nouveau mot de passe (optionnel)'
                                : 'Mot de passe',
                            prefixIcon: Icon(Icons.lock_outline_rounded),
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (!isEdit && text.length < 6) {
                              return 'Mot de passe obligatoire (minimum 6 caracteres).';
                            }
                            if (isEdit && text.isNotEmpty && text.length < 6) {
                              return 'Minimum 6 caracteres.';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text('Annuler'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (formKey.currentState?.validate() != true) return;
                    Navigator.pop(dialogContext, true);
                  },
                  icon: Icon(Icons.save_rounded),
                  label: Text('Enregistrer'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != true) return;

    final payload = {
      'email': emailCtrl.text.trim(),
      'first_name': firstCtrl.text.trim(),
      'last_name': lastCtrl.text.trim(),
      'phone': phoneCtrl.text.trim(),
      'birth_date': birthCtrl.text.trim(),
      'gender': gender,
      'role': role,
      'is_active': isActive,
    };

    if (passCtrl.text.isNotEmpty) {
      payload['password'] = passCtrl.text;
    }

    try {
      if (isEdit) {
        await UserService.updateAdminUser(user.id, payload);
      } else {
        await UserService.createAdminUser(payload);
      }

      await _loadUsers();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Utilisateur enregistre'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteUser(AdminUser user) async {
    if (_isProtectedAdmin(user)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Le compte administrateur est protege: suppression desactivee.',
            ),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer utilisateur'),
        content: Text('Supprimer ${user.firstName} ${user.lastName} ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Supprimer'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await UserService.deleteAdminUser(user.id);
      await _loadUsers();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Utilisateur supprime'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  String _roleLabel(String role) {
    switch (role.toLowerCase()) {
      case 'admin':
        return 'Admin';
      case 'encadreur':
        return 'Encadreur';
      default:
        return 'Utilisateur';
    }
  }

  bool _isProtectedAdmin(AdminUser user) {
    final role = user.role.toLowerCase().trim();
    final email = user.email.toLowerCase().trim();
    final first = user.firstName.toLowerCase().trim();
    return role == 'admin' ||
        role == 'super_admin' ||
        role == 'superadmin' ||
        email == 'admin@gmail.com' ||
        first == 'admin';
  }

  Widget _buildUserCard(AdminUser u) {
    final fullName = '${u.firstName} ${u.lastName}'.trim();
    final initial = fullName.isNotEmpty ? fullName[0].toUpperCase() : '?';

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: CircleAvatar(child: Text(initial)),
        title: Text(fullName.isNotEmpty ? fullName : u.email),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(u.email),
            SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(_roleLabel(u.role)),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: u.isActive
                      ? Colors.green.shade50
                      : Colors.orange.shade50,
                  label: Text(u.isActive ? 'Actif' : 'Inactif'),
                ),
              ],
            ),
          ],
        ),
        trailing: _isProtectedAdmin(u)
            ? Tooltip(
                message: 'Compte admin protege',
                child: Icon(Icons.lock_outline_rounded, color: Colors.black45),
              )
            : PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') {
                    _showUserForm(user: u);
                  } else if (value == 'delete') {
                    _deleteUser(u);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(value: 'edit', child: Text('Modifier')),
                  PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gestion des utilisateurs',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Creation, edition et controle des comptes.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _showUserForm(),
                icon: Icon(Icons.person_add),
                label: Text('Ajouter'),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadUsers,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_users.isEmpty) {
                  return ListView(
                    children: [
                      SizedBox(height: 90),
                      Icon(
                        Icons.group_off_rounded,
                        size: 60,
                        color: Colors.black38,
                      ),
                      SizedBox(height: 12),
                      Center(
                        child: Text(
                          'Aucun utilisateur trouve.',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                    ],
                  );
                }

                if (constraints.maxWidth >= 980) {
                  return SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.resolveWith<Color?>(
                        (states) => Colors.grey.shade100,
                      ),
                      columns: const [
                        DataColumn(label: Text('Nom')),
                        DataColumn(label: Text('Email')),
                        DataColumn(label: Text('Role')),
                        DataColumn(label: Text('Statut')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: _users
                          .map(
                            (u) => DataRow(
                              cells: [
                                DataCell(
                                  Text('${u.firstName} ${u.lastName}'.trim()),
                                ),
                                DataCell(Text(u.email)),
                                DataCell(Text(_roleLabel(u.role))),
                                DataCell(
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      u.isActive ? 'Actif' : 'Inactif',
                                    ),
                                    backgroundColor: u.isActive
                                        ? Colors.green.shade50
                                        : Colors.orange.shade50,
                                  ),
                                ),
                                DataCell(
                                  _isProtectedAdmin(u)
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.lock_outline_rounded,
                                              size: 18,
                                              color: Colors.black45,
                                            ),
                                            SizedBox(width: 6),
                                            Text('Protege'),
                                          ],
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'Modifier',
                                              icon: Icon(Icons.edit_outlined),
                                              onPressed: () =>
                                                  _showUserForm(user: u),
                                            ),
                                            IconButton(
                                              tooltip: 'Supprimer',
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                color: Colors.red.shade700,
                                              ),
                                              onPressed: () => _deleteUser(u),
                                            ),
                                          ],
                                        ),
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  );
                }

                return ListView.separated(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: _users.length,
                  separatorBuilder: (_, __) => SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildUserCard(_users[index]),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _SelectQuestionnairePlaceholder extends StatelessWidget {
  final VoidCallback onGoToQuestionnaires;

  _SelectQuestionnairePlaceholder({required this.onGoToQuestionnaires});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            Icon(Icons.assignment, size: 64, color: Colors.grey),

            SizedBox(height: 12),

            Text(
              'Sélectionnez un questionnaire',

              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),

            SizedBox(height: 8),

            Text(
              'Allez dans l\'onglet Questionnaires puis choisissez un questionnaire pour ajouter des questions.',

              textAlign: TextAlign.center,

              style: TextStyle(color: Colors.grey),
            ),

            SizedBox(height: 16),

            ElevatedButton(
              onPressed: onGoToQuestionnaires,

              child: Text('Aller aux questionnaires'),
            ),
          ],
        ),
      ),
    );
  }
}
