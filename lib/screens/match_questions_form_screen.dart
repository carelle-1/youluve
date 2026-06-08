import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import '../models/questionnaire.dart';

import '../services/user_service.dart';

class MatchQuestionsFormScreen extends StatefulWidget {
  final int matchId;

  final String? partnerName;

  MatchQuestionsFormScreen({
    super.key,

    required this.matchId,

    this.partnerName,
  });

  @override
  State<MatchQuestionsFormScreen> createState() =>
      _MatchQuestionsFormScreenState();
}

class _MatchQuestionsFormScreenState extends State<MatchQuestionsFormScreen> {
  bool _loading = true;

  Questionnaire? _questionnaire;

  final Map<String, TextEditingController> _controllers = {};

  bool _alreadyCompleted = false;
  final PageController _pageController = PageController();
  int _currentQuestionIndex = 0;

  @override
  void initState() {
    super.initState();

    _checkAndLoad();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _pageController.dispose();

    super.dispose();
  }

  Future<void> _checkAndLoad() async {
    setState(() => _loading = true);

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
      // ignore and continue
    }

    await _loadQuestionnaire();
  }

  Future<void> _loadQuestionnaire() async {
    if (!mounted) return;
    setState(() => _loading = true);

    try {
      final q = await UserService.getMatchQuestionnaire(widget.matchId);
      if (!mounted) return;

      setState(() {
        _questionnaire = q;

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

  Future<void> _submit() async {
    if (_alreadyCompleted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Vous avez déjà répondu à ce questionnaire.'),

            backgroundColor: Colors.orange,
          ),
        );
      }

      return;
    }

    if (_questionnaire == null) return;

    final answers = <Map<String, dynamic>>[];

    final questions = _questionnaire!.questions ?? [];

    for (final q in questions) {
      final controller = _controllers[q.id] ?? TextEditingController();

      _controllers[q.id] = controller;

      answers.add({
        'question': q.id,

        'choice': null,

        'answer_text': controller.text.trim(),
      });
    }

    try {
      await UserService.submitMatchAnswers(
        matchId: widget.matchId,

        questionnaireId: _questionnaire!.id,

        answers: answers,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Réponses enregistrées'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final questions = _questionnaire?.questions ?? [];

    final cleanPartnerName = (widget.partnerName ?? '')
        .trim()
        .replaceAll('-', ' ')
        .replaceAll('  ', ' ');
    final title = cleanPartnerName.isEmpty
        ? 'Questionnaire partenaire'
        : 'Questionnaire de $cleanPartnerName';

    return Scaffold(
      appBar: AppBar(title: Text(title), backgroundColor: AppColors.primary),

      body: _alreadyCompleted
          ? Center(child: Text('Vous avez déjà répondu à ce questionnaire.'))
          : questions.isEmpty
          ? Center(child: Text('Aucune question disponible'))
          : Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        'Question ${_currentQuestionIndex + 1}/${questions.length}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    scrollDirection: Axis.horizontal,
                    onPageChanged: (index) {
                      if (!mounted) return;
                      setState(() => _currentQuestionIndex = index);
                    },
                    itemCount: questions.length,
                    itemBuilder: (context, index) {
                      final q = questions[index];
                      final controller = _controllers.putIfAbsent(
                        q.id,
                        () => TextEditingController(),
                      );
                      return Padding(
                        padding: EdgeInsets.all(16),
                        child: Card(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  q.text,
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                SizedBox(height: 8),
                                Expanded(
                                  child: TextField(
                                    controller: controller,
                                    maxLines: null,
                                    expands: true,
                                    decoration: InputDecoration(
                                      hintText: 'Votre réponse',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),

      bottomNavigationBar: Padding(
        padding: EdgeInsets.all(16),

        child: Row(
          children: [
            if (_currentQuestionIndex > 0)
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    _pageController.previousPage(
                      duration: Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    );
                  },
                  child: Text('Précédent'),
                ),
              ),
            if (_currentQuestionIndex > 0) SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _currentQuestionIndex == questions.length - 1
                    ? _submit
                    : () {
                        _pageController.nextPage(
                          duration: Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                child: Text(
                  _currentQuestionIndex == questions.length - 1
                      ? 'Enregistrer'
                      : 'Suivant',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
