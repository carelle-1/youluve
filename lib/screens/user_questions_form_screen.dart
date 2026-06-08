import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import '../services/user_service.dart';
import '../services/auth_service.dart';
import '../services/gemini_service.dart';
import '../services/firestore_social_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/questionnaire.dart';

class UserQuestionsFormScreen extends StatefulWidget {
  final String? targetUserId;

  UserQuestionsFormScreen({super.key, this.targetUserId});

  @override
  State<UserQuestionsFormScreen> createState() =>
      _UserQuestionsFormScreenState();
}

class _UserQuestionsFormScreenState extends State<UserQuestionsFormScreen> {
  Questionnaire? _questionnaire;
  bool _loading = true;
  bool _submitting = false;
  final Map<String, String> _answers = {};
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String?> _selectedChoices = {};
  final Map<String, TextEditingController> _otherControllers = {};
  int _currentQuestionIndex = 0;
  final PageController _pageController = PageController();

  // Informations sur l'utilisateur cible
  String? _targetUserId;
  String? _targetUserName;
  String? _targetUserAvatarUrl;

  @override
  void initState() {
    super.initState();
    _initTargetUser();
    _load();
  }

  Future<void> _initTargetUser() async {
    String? userId = widget.targetUserId;
    if (userId == null || userId.isEmpty) {
      try {
        final currentUserId = await ApiService.getUserId();
        userId = currentUserId?.toString();
      } catch (e) {
        debugPrint('Erreur obtention userId: $e');
        userId = null;
      }
    }
    _targetUserId = userId;
    debugPrint('[UserQuestionsForm] targetUserId: $_targetUserId');

    if (_targetUserId != null && _targetUserId!.isNotEmpty) {
      try {
        int? numericUserId = int.tryParse(_targetUserId!);
        if (numericUserId != null) {
          final userProfile = await UserService.getUserProfile(numericUserId);
          debugPrint('[UserQuestionsForm] userProfile complet: $userProfile');
          if (userProfile != null && mounted) {
            setState(() {
              // Récupérer le nom avec plusieurs fallbacks
              final firstName = userProfile['first_name']?.toString() ?? '';
              final lastName = userProfile['last_name']?.toString() ?? '';
              final username = userProfile['username']?.toString() ?? '';
              final name = userProfile['name']?.toString() ?? '';

              _targetUserName = '$firstName $lastName'.trim();
              if (_targetUserName!.isEmpty) {
                _targetUserName = username.isNotEmpty ? username : name;
              }
              if (_targetUserName!.isEmpty) {
                _targetUserName = 'Utilisateur';
              }

              // Récupérer l'avatar avec plusieurs fallbacks de champs
              _targetUserAvatarUrl =
                  userProfile['profile_image_url']?.toString() ??
                  userProfile['profile_image']?.toString() ??
                  userProfile['avatar_url']?.toString() ??
                  userProfile['photo']?.toString() ??
                  userProfile['image']?.toString() ??
                  userProfile['picture']?.toString();

              debugPrint('[UserQuestionsForm] nom: $_targetUserName');
              debugPrint(
                '[UserQuestionsForm] avatarUrl: $_targetUserAvatarUrl',
              );
            });
          }
        } else {
          debugPrint('ID utilisateur cible non numérique: $_targetUserId');
        }
      } catch (e) {
        debugPrint('Erreur chargement profil utilisateur cible: $e');
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _otherControllers.values) {
      controller.dispose();
    }
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final questionnaire = await UserService.getProfileQuestionnaire();
      if (!mounted) return;
      setState(() {
        _questionnaire = questionnaire;
        _loading = false;
      });
      await _loadAnswers();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loadAnswers() async {
    try {
      final answers = await UserService.getProfileAnswers();
      for (final a in answers) {
        final qid = a['question']?.toString();
        final text = a['answer_text']?.toString() ?? '';
        final choiceId = a['choice']?.toString();
        if (qid != null) {
          _answers[qid] = text;
          if (choiceId != null && choiceId.isNotEmpty) {
            _selectedChoices[qid] = choiceId;
          } else if (text.isNotEmpty) {
            _selectedChoices[qid] = 'other';
          }
          final controller = _controllers[qid];
          if (controller != null && controller.text != text) {
            controller.text = text;
          }
          final otherController = _otherControllers[qid];
          if (otherController != null && otherController.text != text) {
            otherController.text = text;
          }
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _save() async {
    if (_submitting) return;
    final questionnaire = _questionnaire;
    if (questionnaire == null) return;

    setState(() => _submitting = true);
    final payload = <Map<String, dynamic>>[];
    for (final q in questionnaire.questions ?? []) {
      final answer = _answers[q.id];
      final selectedChoice = _selectedChoices[q.id];
      final hasChoices = (q.choices ?? []).isNotEmpty;
      if (hasChoices) {
        if (selectedChoice == null || selectedChoice.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Veuillez choisir une réponse pour: ${q.text}'),
                backgroundColor: Colors.orange,
              ),
            );
          }
          setState(() => _submitting = false);
          return;
        }
        payload.add({'question': q.id, 'choice': selectedChoice});
      } else {
        if (answer == null || answer.trim().isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Veuillez répondre à: ${q.text}'),
                backgroundColor: Colors.orange,
              ),
            );
          }
          setState(() => _submitting = false);
          return;
        }
        payload.add({'question': q.id, 'answer_text': answer.trim()});
      }
    }

    try {
      await UserService.submitProfileAnswers(questionnaire.id!, payload);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Réponses enregistrées avec succès'),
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
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _nextQuestion() {
    if (_currentQuestionIndex < (_questionnaire?.questions?.length ?? 0) - 1) {
      _pageController.nextPage(
        duration: Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _previousQuestion() {
    if (_currentQuestionIndex > 0) {
      _pageController.previousPage(
        duration: Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _showExitConfirmation(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Quitter ?',
          style: TextStyle(color: AppColors.primaryDark),
        ),
        content: Text(
          'Vos réponses non sauvegardées seront perdues.',
          style: TextStyle(color: Colors.grey[700]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Annuler', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            child: Text('Quitter', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingScreen() {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: AppColors.primary),
            SizedBox(height: 24),
            Text(
              'Chargement du questionnaire...',
              style: TextStyle(fontSize: 16, color: AppColors.primaryDark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorScreen() {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'Formulaire',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: AppColors.primary,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 80, color: Colors.grey[300]),
              SizedBox(height: 20),
              Text(
                'Erreur de chargement',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark,
                ),
              ),
              SizedBox(height: 12),
              Text(
                'Impossible de charger le questionnaire. Vérifiez votre connexion.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.black54),
              ),
              SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _load,
                icon: Icon(Icons.refresh),
                label: Text('Réessayer'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTargetUserAvatar() {
    debugPrint(
      '[UserQuestionsForm] Building avatar - name: $_targetUserName, avatarUrl: $_targetUserAvatarUrl',
    );
    final initials = _targetUserName?.isNotEmpty == true
        ? _targetUserName!
              .split(' ')
              .map((n) => n[0])
              .take(2)
              .join()
              .toUpperCase()
        : '?';

    return Container(
      padding: EdgeInsets.symmetric(vertical: 20, horizontal: 20),
      // DEBUG: Décommentez la ligne ci-dessous pour voir si le widget est présent
      // color: Colors.red.withOpacity(0.3),
      child: Center(
        child: Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [AppColors.primary, AppColors.primaryDark],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withOpacity(0.3),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipOval(
            child:
                _targetUserAvatarUrl != null && _targetUserAvatarUrl!.isNotEmpty
                ? Image.network(
                    _targetUserAvatarUrl!,
                    fit: BoxFit.cover,
                    width: 100,
                    height: 100,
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
      ),
    );
  }

  Widget _buildAvatarInitials(String initials) {
    return Center(
      child: Text(
        initials,
        style: TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    debugPrint(
      '[UserQuestionsForm] build: loading=$_loading, avatarUrl=$_targetUserAvatarUrl',
    );
    if (_loading) {
      return _buildLoadingScreen();
    }

    final questionnaire = _questionnaire;
    if (questionnaire == null) {
      return _buildErrorScreen();
    }

    final questions = questionnaire.questions ?? [];
    if (questions.isEmpty) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(
            'Formulaire',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
          ),
          backgroundColor: AppColors.primary,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.question_answer, size: 80, color: Colors.grey[300]),
                SizedBox(height: 20),
                Text(
                  'Aucune question disponible',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryDark,
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Le questionnaire est actuellement vide ou en cours de préparation.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: Colors.black54),
                ),
                SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _load,
                  icon: Icon(Icons.refresh),
                  label: Text('Actualiser'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'Questionnaire',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: AppColors.primary,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => _showExitConfirmation(context),
        ),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // En-tête avec titre et description
              Container(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      questionnaire.title,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    SizedBox(height: 8),
                    if (questionnaire.description.isNotEmpty)
                      Text(
                        questionnaire.description,
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.black54,
                          height: 1.4,
                        ),
                      ),
                  ],
                ),
              ),

              // Photo de profil de l'utilisateur cible
              _buildTargetUserAvatar(),

              // Liste des questions avec PageView
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: questions.length,
                  onPageChanged: (index) {
                    _saveAnswerForIndex(_currentQuestionIndex);
                    setState(() {
                      _currentQuestionIndex = index;
                    });
                  },
                  itemBuilder: (context, index) {
                    return _buildQuestionCard(questions[index], index);
                  },
                ),
              ),

              // Navigation et boutons
              Container(
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withOpacity(0.1),
                      blurRadius: 10,
                      offset: Offset(0, -2),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _currentQuestionIndex > 0
                              ? _previousQuestion
                              : null,
                          icon: Icon(Icons.arrow_back_ios, size: 16),
                          label: Text('Précédent'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.grey[100],
                            foregroundColor: Colors.black87,
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed:
                              _currentQuestionIndex < questions.length - 1
                              ? _nextQuestion
                              : null,
                          icon: Text('Suivant'),
                          label: Icon(Icons.arrow_forward_ios, size: 16),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 16),
                    if (_currentQuestionIndex == questions.length - 1)
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _submitting ? null : _save,
                          icon: _submitting
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(Icons.check_circle_outline),
                          label: Text(
                            _submitting
                                ? 'Enregistrement...'
                                : 'Sauvegarder et quitter',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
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
  }

  Widget _buildQuestionCard(Question question, int index) {
    final controller = _controllers.putIfAbsent(
      question.id,
      () => TextEditingController(text: _answers[question.id] ?? ''),
    );
    final otherController = _otherControllers.putIfAbsent(
      question.id,
      () => TextEditingController(text: _answers[question.id] ?? ''),
    );
    final selectedChoice = _selectedChoices[question.id];

    return Container(
      margin: EdgeInsets.all(16),
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            blurRadius: 20,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryDark],
                  ),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  question.text,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 20),
          if (question.choices != null && question.choices!.isNotEmpty)
            ..._buildChoiceOptions(
              question,
              selectedChoice,
              controller,
              otherController,
            )
          else
            TextFormField(
              controller: controller,
              onChanged: (value) {
                _answers[question.id] = value;
              },
              maxLines: 4,
              minLines: 3,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: 'Entrez votre réponse...',
                prefixIcon: Icon(Icons.edit_outlined, color: AppColors.primary),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey[300]!),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey[300]!),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.primary, width: 2),
                ),
                filled: true,
                fillColor: Colors.grey[50],
                contentPadding: EdgeInsets.all(16),
              ),
              style: TextStyle(fontSize: 16),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildChoiceOptions(
    Question question,
    String? selectedChoice,
    TextEditingController controller,
    TextEditingController otherController,
  ) {
    return question.choices!.map((choice) {
      final isSelected = selectedChoice == choice.id;
      return Container(
        margin: EdgeInsets.only(bottom: 10),
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedChoices[question.id] = choice.id;
              _answers[question.id] = '';
              controller.text = '';
              otherController.text = '';
            });
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withOpacity(0.1)
                  : Colors.grey[50],
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? AppColors.primary : Colors.grey[300]!,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? AppColors.primary : Colors.grey[400]!,
                      width: 2,
                    ),
                  ),
                  child: isSelected
                      ? Center(
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      : null,
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    choice.text,
                    style: TextStyle(
                      fontSize: 16,
                      color: isSelected ? AppColors.primary : Colors.black87,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  void _saveAnswerForIndex(int index) {
    if (index >= 0 && index < (_questionnaire?.questions?.length ?? 0)) {
      final question = _questionnaire!.questions![index];
      if (question.choices != null && question.choices!.isNotEmpty) {
        final selected = _selectedChoices[question.id];
        if (selected == null || selected.isEmpty) {
          _answers[question.id] = '';
        }
      }
    }
  }
}
