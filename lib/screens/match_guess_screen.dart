import 'package:flutter/material.dart';
import 'dart:math' as math;

import '../theme/app_colors.dart';
import 'chat_screen.dart';

import '../models/questionnaire.dart';

import '../models/social.dart';

import '../services/user_service.dart';

import '../utils/encoding_helper.dart';

class MatchGuessScreen extends StatefulWidget {
  final int matchId;

  final UserSummary partner;

  MatchGuessScreen({super.key, required this.matchId, required this.partner});

  @override
  State<MatchGuessScreen> createState() => _MatchGuessScreenState();
}

class _MatchGuessScreenState extends State<MatchGuessScreen>
    with TickerProviderStateMixin {
  bool _loading = true;

  bool _submitting = false;

  Questionnaire? _questionnaire;

  final Map<String, TextEditingController> _textControllers = {};

  final Map<String, String> _selectedChoice = {};

  bool _alreadyCompleted = false;
  final PageController _pageController = PageController();
  int _currentQuestionIndex = 0;
  late final AnimationController _festiveController;
  late final AnimationController _contentController;
  late final Animation<double> _contentAnimation;

  String? _partnerAvatarUrl;

  @override
  void initState() {
    super.initState();
    _festiveController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 6200),
    )..repeat();
    _contentController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 550),
    );
    _contentAnimation = CurvedAnimation(
      parent: _contentController,
      curve: Curves.easeOutCubic,
    );
    _contentController.forward();

    _checkAndLoad();
  }

  @override
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    _pageController.dispose();
    _festiveController.dispose();
    _contentController.dispose();

    super.dispose();
  }

  Future<void> _checkAndLoad() async {
    setState(() => _loading = true);

    await _loadPartnerAvatar();

    try {
      final matches = await UserService.getMatches();

      final match = matches.where((m) => m.id == widget.matchId).toList();

      if (match.isNotEmpty && match.first.completedForUser) {
        if (!mounted) return;

        setState(() {
          _alreadyCompleted = true;

          _loading = false;
        });

        return;
      }
    } catch (_) {
      // ignore and continue to load questionnaire
    }

    await _loadQuestionnaire();
  }

  Future<void> _loadPartnerAvatar() async {
    try {
      final partnerProfile = await UserService.getUserProfile(
        widget.partner.id,
      );
      if (partnerProfile != null && mounted) {
        final avatarUrl = partnerProfile['avatar_url']?.toString();
        final profileImageUrl = partnerProfile['profile_image_url']?.toString();
        final imageUrl = avatarUrl ?? profileImageUrl;
        if (imageUrl != null && imageUrl.isNotEmpty) {
          setState(() {
            _partnerAvatarUrl = imageUrl;
          });
        }
      }
    } catch (e) {
      debugPrint('[MatchGuessScreen] Error loading partner avatar: $e');
    }
  }

  Future<void> _loadQuestionnaire() async {
    setState(() => _loading = true);

    try {
      final q = await UserService.getMatchQuestionnaire(widget.matchId);

      if (!mounted) return;

      setState(() {
        _questionnaire = q;

        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (_alreadyCompleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Vous avez déjà répondu à ce questionnaire.'),

          backgroundColor: Colors.orange,
        ),
      );

      return;
    }

    if (_submitting) {
      return;
    }

    final q = _questionnaire;

    if (q == null || q.questions == null) return;

    final answers = <Map<String, dynamic>>[];

    for (final question in q.questions!) {
      final qid = int.tryParse(question.id) ?? question.id;

      if (question.choices != null && question.choices!.isNotEmpty) {
        final selected = _selectedChoice[question.id];

        if (selected == null) continue;

        Choice? selectedChoiceModel;
        for (final c in question.choices!) {
          if (c.id == selected) {
            selectedChoiceModel = c;
            break;
          }
        }
        final isCustomChoice = selectedChoiceModel?.isCustom == true;
        final choiceId = int.tryParse(selected) ?? selected;

        answers.add({
          'question': qid,

          'choice': isCustomChoice ? null : choiceId,

          'answer_text': isCustomChoice
              ? (selectedChoiceModel?.text ?? '')
              : '',
        });
      } else {
        final ctrl = _textControllers.putIfAbsent(
          question.id,

          () => TextEditingController(),
        );

        final text = ctrl.text.trim();

        if (text.isEmpty) continue;

        answers.add({'question': qid, 'choice': null, 'answer_text': text});
      }
    }

    if (answers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Veuillez répondre au moins à une question.'),

          backgroundColor: Colors.orange,
        ),
      );

      return;
    }

    try {
      setState(() {
        _submitting = true;
      });

      final data = await UserService.submitMatchAnswers(
        matchId: widget.matchId,

        questionnaireId: _questionnaire!.id,

        answers: answers,
      );

      if (!mounted) return;

      setState(() {
        _submitting = false;
      });

      final scoreUser = data['score_user'];

      final scoreGlobal = data['score_global'];

      await showGeneralDialog(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'score-popup',
        barrierColor: Colors.black.withOpacity(0.45),
        transitionDuration: Duration(milliseconds: 320),
        pageBuilder: (_, __, ___) {
          return Center(
            child: _ScoreCelebrationDialog(
              scoreUser: scoreUser,
              scoreGlobal: scoreGlobal,
              onClose: () => _showFestiveAnimationAndNavigate(scoreUser),
            ),
          );
        },
        transitionBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
              ),
              child: child,
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _showFestiveAnimationAndNavigate(dynamic scoreUser) async {
    // Fermer le popup de score
    Navigator.of(context).pop();

    // Attendre un peu pour laisser le popup se fermer
    await Future.delayed(Duration(milliseconds: 100));

    if (!mounted) return;

    // Afficher l'animation festive
    await showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'festive-animation',
      barrierColor: Colors.transparent,
      transitionDuration: Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) {
        return _FestiveAnimationOverlay(
          onComplete: () => Navigator.of(context).pop(),
        );
      },
      transitionBuilder: (_, animation, __, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    );

    // Naviguer vers le chat
    await _openPartnerChat(scoreUser);
  }

  Future<void> _openPartnerChat(dynamic scoreUser) async {
    Navigator.of(context).pop();
    try {
      final convo = await UserService.createConversation(widget.partner.id);
      if (!mounted) return;
      final friends = await UserService.getFriends();
      if (!mounted) return;
      final isOnline = friends.any(
        (f) => f.id == widget.partner.id && f.isOnline,
      );
      final normalizedScore = scoreUser is num
          ? scoreUser.toDouble()
          : double.tryParse(scoreUser?.toString() ?? '');
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatDetailScreen(
            conversationId: convo.id,
            partner: convo.partner,
            scoreGlobal: normalizedScore,
            isOnline: isOnline,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible d\'ouvrir la discussion: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildFestiveBackground() {
    return AnimatedBuilder(
      animation: _festiveController,
      builder: (context, _) {
        final t = _festiveController.value;
        return Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFFF0F8),
                      Color(0xFFFFE4F2),
                      Color(0xFFF8ECFF),
                    ],
                  ),
                ),
              ),
            ),
            ...List.generate(16, (i) {
              final progress = (t + i * 0.07) % 1.0;
              final left = 18.0 + ((i * 39) % 320);
              final top = 40.0 + (progress * 620);
              final sway = math.sin((progress * 2 * math.pi) + i) * 16;
              final size = 8.0 + ((i % 4) * 2.4);
              return Positioned(
                left: left + sway,
                top: top,
                child: Opacity(
                  opacity: 0.14 + (0.18 * (1 - progress)),
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: i.isEven ? Color(0xFFD80E78) : Color(0xFF7C4DFF),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _buildPartnerAvatar() {
    final firstName = EncodingHelper.fixEncoding(widget.partner.firstName);
    final lastName = EncodingHelper.fixEncoding(widget.partner.lastName);
    final partnerName = '$firstName $lastName'
        .trim()
        .replaceAll('-', ' ')
        .replaceAll('  ', ' ');
    final initials = partnerName.isNotEmpty
        ? partnerName
              .split(' ')
              .where((n) => n.isNotEmpty)
              .map((n) => n.isNotEmpty ? n[0] : '')
              .take(2)
              .join()
              .toUpperCase()
        : '?';

    return Container(
      padding: EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          Container(
            width: 130,
            height: 130,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFFD80E78), Color(0xFFFF6F00)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0xFFD80E78).withOpacity(0.5),
                  blurRadius: 25,
                  offset: Offset(0, 10),
                ),
              ],
              border: Border.all(color: Colors.white, width: 4),
            ),
            child: ClipOval(
              child: _partnerAvatarUrl != null && _partnerAvatarUrl!.isNotEmpty
                  ? Image.network(
                      _partnerAvatarUrl!,
                      fit: BoxFit.cover,
                      width: 130,
                      height: 130,
                      errorBuilder: (_, __, ___) =>
                          _buildAvatarInitials(initials),
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Center(
                          child: CircularProgressIndicator(
                            value: loadingProgress.expectedTotalBytes != null
                                ? loadingProgress.cumulativeBytesLoaded /
                                      loadingProgress.expectedTotalBytes!
                                : null,
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        );
                      },
                    )
                  : _buildAvatarInitials(initials),
            ),
          ),
          SizedBox(height: 14),
          Text(
            partnerName.isNotEmpty ? partnerName : 'Votre partenaire',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryDark,
            ),
          ),
          SizedBox(height: 6),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: Color(0xFFFFE3F2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Devinez sa personnalité',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFFD80E78),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarInitials(String initials) {
    return Center(
      child: Text(
        initials,
        style: TextStyle(
          fontSize: 44,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildStateCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 18),
        padding: EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 16,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: AppColors.primary),
            SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDark,
                fontSize: 16,
              ),
            ),
            SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[700], fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuestionCard(Question q, int index, int totalQuestions) {
    return FadeTransition(
      opacity: _contentAnimation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(0.06, 0.04),
          end: Offset.zero,
        ).animate(_contentAnimation),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Color(0xFFD80E78).withOpacity(0.13),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    q.text,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: Colors.black,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 14),
                  Expanded(
                    child: (q.choices != null && q.choices!.isNotEmpty)
                        ? ListView.separated(
                            itemCount: q.choices!.length,
                            separatorBuilder: (_, __) => SizedBox(height: 10),
                            itemBuilder: (context, i) {
                              final c = q.choices![i];
                              final selected = _selectedChoice[q.id] == c.id;
                              return AnimatedContainer(
                                duration: Duration(milliseconds: 220),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  color: selected
                                      ? Color(0xFFFFE3F2)
                                      : Colors.white,
                                  border: Border.all(
                                    color: selected
                                        ? Color(0xFFD80E78)
                                        : Color(0xFFFFD2E8),
                                    width: 1.4,
                                  ),
                                ),
                                child: RadioListTile<String>(
                                  value: c.id,
                                  groupValue: _selectedChoice[q.id],
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedChoice[q.id] = val ?? '';
                                    });
                                  },
                                  activeColor: Color(0xFFD80E78),
                                  title: Text(
                                    c.text,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: Colors.black,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              );
                            },
                          )
                        : TextField(
                            controller: _textControllers.putIfAbsent(
                              q.id,
                              () => TextEditingController(),
                            ),
                            maxLines: null,
                            expands: true,
                            style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Votre réponse...',
                              hintStyle: TextStyle(color: Colors.grey[500]),
                              filled: true,
                              fillColor: Color(0xFFFFF8FC),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: Color(0xFFFFC9E4),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: Color(0xFFFFC9E4),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: Color(0xFFD80E78),
                                  width: 1.6,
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

  @override
  Widget build(BuildContext context) {
    final firstName = EncodingHelper.fixEncoding(widget.partner.firstName);
    final lastName = EncodingHelper.fixEncoding(widget.partner.lastName);
    final partnerName = '$firstName $lastName'
        .trim()
        .replaceAll('-', ' ')
        .replaceAll('  ', ' ');
    final questions = _questionnaire?.questions ?? const <Question>[];
    final totalQuestions = questions.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          // 'Devinez ${partnerName.isNotEmpty ? partnerName : 'votre partenaire'}',
          'personnalité de  ${partnerName.isNotEmpty ? partnerName : 'votre partenaire'}',
        ),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              // colors: [Color(0xFFFF9800), Color(0xFFFF6F00)],
              colors: [Color.fromARGB(255, 250, 27, 183), Color(0xFFFF6F00)],
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(child: _buildFestiveBackground()),
          if (_loading)
            Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            )
          else if (_alreadyCompleted)
            _buildStateCard(
              icon: Icons.check_circle_rounded,
              title: 'Questionnaire déjà terminé',
              subtitle: 'Vous avez déjà répondu à ce questionnaire.',
            )
          else if (_questionnaire == null || totalQuestions == 0)
            _buildStateCard(
              icon: Icons.quiz_outlined,
              title: 'Aucune question disponible',
              subtitle: 'Réessayez un peu plus tard.',
            )
          else
            Column(
              children: [
                _buildPartnerAvatar(),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    scrollDirection: Axis.horizontal,
                    onPageChanged: (index) {
                      if (!mounted) return;
                      setState(() => _currentQuestionIndex = index);
                      _contentController
                        ..reset()
                        ..forward();
                    },
                    itemCount: totalQuestions,
                    itemBuilder: (context, index) {
                      final q = questions[index];
                      return _buildQuestionCard(q, index, totalQuestions);
                    },
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 18),
                  child: Row(
                    children: [
                      if (_currentQuestionIndex > 0)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              _pageController.previousPage(
                                duration: Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.symmetric(vertical: 13),
                              foregroundColor: Color(0xFFD80E78),
                              side: BorderSide(color: Color(0xFFD80E78)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              'Précédent',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      if (_currentQuestionIndex > 0) SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _submitting
                              ? null
                              : (_currentQuestionIndex == (totalQuestions - 1)
                                    ? _submit
                                    : () {
                                        _pageController.nextPage(
                                          duration: Duration(milliseconds: 260),
                                          curve: Curves.easeOutCubic,
                                        );
                                      }),
                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                            backgroundColor: Color(0xFFD80E78),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _submitting
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Chargement...',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      _currentQuestionIndex ==
                                              (totalQuestions - 1)
                                          ? 'Soumettre'
                                          : 'Suivant',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Icon(
                                      _currentQuestionIndex ==
                                              (totalQuestions - 1)
                                          ? Icons.check_circle_rounded
                                          : Icons.arrow_forward_rounded,
                                      size: 18,
                                    ),
                                  ],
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
  }
}

class _ScoreCelebrationDialog extends StatefulWidget {
  final dynamic scoreUser;
  final dynamic scoreGlobal;
  final VoidCallback onClose;

  const _ScoreCelebrationDialog({
    required this.scoreUser,
    required this.scoreGlobal,
    required this.onClose,
  });

  @override
  State<_ScoreCelebrationDialog> createState() =>
      _ScoreCelebrationDialogState();
}

class _ScoreCelebrationDialogState extends State<_ScoreCelebrationDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isAnimating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _label(dynamic value) {
    if (value == null) return '-';
    final n = value is num
        ? value.toDouble()
        : double.tryParse(value.toString());
    if (n == null) return '-';
    return '${n.round()}%';
  }

  void _handleContinue() {
    if (_isAnimating) return;
    setState(() => _isAnimating = true);
    widget.onClose();
  }

  Widget _bubbleLayer() {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Stack(
            children: List.generate(18, (index) {
              final progress = (t + (index * 0.11)) % 1.0;
              final bubbleSize = 7.0 + ((index % 5) * 2.4);
              final leftBase = 16.0 + ((index * 31) % 260);
              final wave = math.sin((t * 2 * math.pi) + index) * 7;
              final bottom = 6.0 + (progress * 250);
              final opacity = (1 - progress).clamp(0.12, 0.45);
              return Positioned(
                left: leftBase + wave,
                bottom: bottom,
                child: Container(
                  width: bubbleSize,
                  height: bubbleSize,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(opacity),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(opacity + 0.12),
                      width: 1,
                    ),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 330,
        margin: EdgeInsets.symmetric(horizontal: 20),
        padding: EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.primary,
              AppColors.primaryDark,
              AppColors.primaryDarker,
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.25),
              blurRadius: 22,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(child: _bubbleLayer()),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.celebration, color: Colors.white, size: 38),
                SizedBox(height: 10),
                Text(
                  'Score obtenu !',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 14),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withOpacity(0.22)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Votre score: ${_label(widget.scoreUser)}',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Score global: ${_label(widget.scoreGlobal)}',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.95),
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 14),
                Text(
                  'Bravo ! Continuez, la compatibilite se construit aussi dans le temps.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.95),
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isAnimating ? null : _handleContinue,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primaryDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _isAnimating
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
                        : Text('Continuer'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Animation overlay with hearts going up and down
class _FestiveAnimationOverlay extends StatefulWidget {
  final VoidCallback onComplete;

  const _FestiveAnimationOverlay({required this.onComplete});

  @override
  State<_FestiveAnimationOverlay> createState() =>
      _FestiveAnimationOverlayState();
}

class _FestiveAnimationOverlayState extends State<_FestiveAnimationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final List<_HeartParticle> _hearts = [];
  final math.Random _random = math.Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 3500),
    );

    // Generate heart particles
    _generateHearts();

    // Start animation
    _controller.forward();

    // Notify completion after animation
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onComplete();
      }
    });
  }

  void _generateHearts() {
    // Create hearts that go UP (rising hearts)
    for (int i = 0; i < 20; i++) {
      _hearts.add(
        _HeartParticle(
          startX: _random.nextDouble(),
          startY: 1.2, // Start from below the screen
          endY: -0.2, // End above the screen
          size: 20 + _random.nextDouble() * 25,
          delay: _random.nextDouble() * 0.4,
          isRising: true,
          sway: (_random.nextDouble() - 0.5) * 60,
          color: _getRandomHeartColor(),
        ),
      );
    }

    // Create hearts that go DOWN (falling hearts)
    for (int i = 0; i < 15; i++) {
      _hearts.add(
        _HeartParticle(
          startX: _random.nextDouble(),
          startY: -0.2, // Start from above the screen
          endY: 1.2, // End below the screen
          size: 15 + _random.nextDouble() * 20,
          delay: _random.nextDouble() * 0.5,
          isRising: false,
          sway: (_random.nextDouble() - 0.5) * 40,
          color: _getRandomHeartColor(),
        ),
      );
    }
  }

  Color _getRandomHeartColor() {
    final colors = [
      Color(0xFFE91E63), // Pink
      Color(0xFFD80E78), // Magenta
      Color(0xFFFF4081), // Accent pink
      Color(0xFFFF80AB), // Light pink
      Color(0xFFF48FB1), // Pale pink
      Color(0xFFFF1744), // Red
      Color(0xFFFF5252), // Light red
    ];
    return colors[_random.nextInt(colors.length)];
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _HeartAnimationPainter(
              hearts: _hearts,
              progress: _controller.value,
            ),
            child: SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _HeartParticle {
  final double startX;
  final double startY;
  final double endY;
  final double size;
  final double delay;
  final bool isRising;
  final double sway;
  final Color color;

  _HeartParticle({
    required this.startX,
    required this.startY,
    required this.endY,
    required this.size,
    required this.delay,
    required this.isRising,
    required this.sway,
    required this.color,
  });
}

class _HeartAnimationPainter extends CustomPainter {
  final List<_HeartParticle> hearts;
  final double progress;

  _HeartAnimationPainter({required this.hearts, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    for (final heart in hearts) {
      // Calculate individual progress with delay
      double heartProgress = (progress - heart.delay) / (1 - heart.delay);
      heartProgress = heartProgress.clamp(0.0, 1.0);

      // Use ease-out curve for smoother animation
      heartProgress = (1 - math.pow(1 - heartProgress, 3)).toDouble();

      if (heartProgress <= 0) continue;

      // Calculate position
      final screenHeight = size.height;
      final screenWidth = size.width;

      final startY = heart.startY * screenHeight;
      final endY = heart.endY * screenHeight;
      final currentY = startY + (endY - startY) * heartProgress;

      // Add sway effect
      final swayOffset = math.sin(heartProgress * math.pi * 2) * heart.sway;
      final currentX = heart.startX * screenWidth + swayOffset;

      // Calculate opacity - fade out at the end
      final opacity = heartProgress < 0.7
          ? 1.0
          : 1.0 - ((heartProgress - 0.7) / 0.3);

      // Calculate scale - grow slightly then shrink
      final scale = heartProgress < 0.3
          ? heartProgress / 0.3 * 0.8 + 0.2
          : 1.0 - (heartProgress - 0.3) / 0.7 * 0.3;

      _drawHeart(
        canvas,
        Offset(currentX, currentY),
        heart.size * scale,
        heart.color.withOpacity(opacity.clamp(0.0, 1.0)),
      );
    }
  }

  void _drawHeart(Canvas canvas, Offset center, double size, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final path = Path();
    final x = center.dx;
    final y = center.dy;
    final w = size;
    final h = size;

    path.moveTo(x, y + h * 0.3);
    path.cubicTo(x - w * 0.5, y - h * 0.3, x - w, y + h * 0.1, x, y + h);
    path.moveTo(x, y + h * 0.3);
    path.cubicTo(x + w * 0.5, y - h * 0.3, x + w, y + h * 0.1, x, y + h);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HeartAnimationPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
