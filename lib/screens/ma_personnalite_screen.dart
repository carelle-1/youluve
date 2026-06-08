import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../services/user_service.dart';
import '../services/auth_service.dart';
import '../services/gemini_service.dart';
import '../services/firestore_social_service.dart';
import '../config/endpoints.dart';
import '../models/questionnaire.dart';

class MaPersonnaliteScreen extends StatefulWidget {
  const MaPersonnaliteScreen({super.key});

  @override
  State<MaPersonnaliteScreen> createState() => _MaPersonnaliteScreenState();
}

class _MaPersonnaliteScreenState extends State<MaPersonnaliteScreen> {
  bool _loading = true;
  String? _userName;
  String? _userGender; // Genre de l'utilisateur (male/female)
  String? _profileImageUrl;
  List<Map<String, String>> _questionAnswerPairs = [];
  String _personalitySummary = '';
  List<String> _renderedPersonalityLines = [];
  String? _geminiPersonalityText; // Texte généré par Gemini
  bool _isGeneratingGemini = false; // Indicateur de génération en cours

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  String? _extractStoredPersonality(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    const keys = [
      'personality_gemini',
      'personality_text',
      'interest',
      'gemini_personality_text',
      'ai_personality_text',
    ];
    for (final key in keys) {
      final value = profile[key]?.toString().trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  Future<void> _loadUserData() async {
    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        final firstName = (data['first_name'] ?? '').toString();
        final lastName = (data['last_name'] ?? '').toString();

        // Récupérer le genre de l'utilisateur
        final gender = (data['gender'] ?? '').toString().trim().toLowerCase();
        String? userGender;
        if (gender == 'male' || gender == 'female') {
          userGender = gender;
        }

        if (mounted) {
          setState(() {
            _userName = '$firstName $lastName'.trim();
            _userGender = userGender;
            _profileImageUrl =
                (data['profile_image_url'] ?? data['profile_image'])
                    ?.toString();
            // Récupérer le texte de personnalité généré par Gemini
            _geminiPersonalityText = _extractStoredPersonality(data);
          });
        }
      }

      try {
        final fsProfile = await FirestoreSocialService.getCurrentUserProfile();
        final freshText = _extractStoredPersonality(fsProfile);
        if (freshText != null && freshText.isNotEmpty && mounted) {
          setState(() {
            _geminiPersonalityText = freshText;
          });
        }
      } catch (_) {}

      final answers = await UserService.getProfileAnswers();
      Questionnaire? questionnaire;
      try {
        questionnaire = await UserService.getProfileQuestionnaire();
      } catch (_) {
        questionnaire = null;
      }
      Map<String, dynamic> template = const {};
      try {
        template = await UserService.getPersonalityTemplate();
      } catch (_) {
        template = const {};
      }

      if (mounted) {
        final pairs = _buildQuestionAnswerPairs(
          questionnaire: questionnaire,
          answers: answers,
        );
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
          _questionAnswerPairs = pairs;
          _loading = false;
          _personalitySummary = _generatePersonalitySummary(answers);
          _renderedPersonalityLines = renderedLines;
        });

        // Générer automatiquement le texte Gemini s'il n'existe pas
        // mais pas bloquer le chargement de la page
        if (answers.isNotEmpty) {
          // Programmer la génération en arrière-plan après le chargement
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _checkAndRegeneratePersonalityTextInBackground();
          });
        }
      }
    } catch (e) {
      debugPrint('Erreur chargement donnees: $e');
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  /// Régénère le texte de personnalité via Gemini
  Future<void> _regenerateGeminiText(
    List<Map<String, dynamic>> answers,
    Questionnaire questionnaire,
  ) async {
    if (_isGeneratingGemini) return;

    setState(() {
      _isGeneratingGemini = true;
    });

    try {
      final generatedText = await GeminiService.generatePersonalityText(
        questionnaire: questionnaire,
        answers: answers,
        userName: _userName,
        gender: _userGender,
      );

      if (generatedText != null && generatedText.isNotEmpty) {
        // Sauvegarder le texte dans le profil
        await UserService.updateProfile({
          'personality_gemini': generatedText,
          'personality_text': generatedText,
          'interest': generatedText,
        });

        if (mounted) {
          setState(() {
            _geminiPersonalityText = generatedText;
          });
        }

        debugPrint('[MaPersonnaliteScreen] Texte Gemini généré et sauvegardé');
      } else {
        // Fallback: utiliser la méthode simple
        final fallbackText = GeminiService.generateFallbackPersonalityText(
          questionnaire: questionnaire,
          answers: answers,
          userName: _userName,
          gender: _userGender,
        );
        await UserService.updateProfile({
          'personality_gemini': fallbackText,
          'personality_text': fallbackText,
          'interest': fallbackText,
        });

        if (mounted) {
          setState(() {
            _geminiPersonalityText = fallbackText;
          });
        }
      }
    } catch (e) {
      debugPrint('[MaPersonnaliteScreen] Erreur génération Gemini: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingGemini = false;
        });
      }
    }
  }

  /// Vérifie si le texte de personnalité contient des IDs et le régénère si nécessaire via Gemini
  Future<void> _checkAndRegeneratePersonalityText(
    List<Map<String, dynamic>> answers,
    Questionnaire? questionnaire,
  ) async {
    if (answers.isEmpty || questionnaire == null) return;

    // Créer une map des questions par ID
    final questionsById = <String, Question>{};
    for (final q in questionnaire.questions ?? []) {
      questionsById[q.id] = q;
    }

    // Vérifier si le texte de personnalité contient des IDs (pattern: IDs avec _c ou IDs longs)
    bool containsIds = false;
    for (final answer in answers) {
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choiceId = answer['choice']?.toString().trim() ?? '';

      // Si answerText est vide et choice contient quelque chose, ou si answerText contient des caractères suspects
      if (answerText.isEmpty && choiceId.isNotEmpty) {
        containsIds = true;
        break;
      }

      // Vérifier si answerText ressemble à un ID
      if (answerText.contains('_c') ||
          (answerText.length > 15 && answerText.contains('_'))) {
        containsIds = true;
        break;
      }
    }

    if (containsIds) {
      debugPrint(
        '[MaPersonnaliteScreen] Texte de personnalité contient des IDs, régénération via Gemini...',
      );
      // Appeler la génération Gemini au lieu de la méthode simple
      await _regenerateGeminiText(answers, questionnaire);
    } else {
      debugPrint(
        '[MaPersonnaliteScreen] Les réponses ne contiennent pas d\'IDs, vérifier si le texte Gemini existe déjà...',
      );
      // Si les réponses sont OK, mais que le texte Gemini n'existe pas, le générer
      if (_geminiPersonalityText == null || _geminiPersonalityText!.isEmpty) {
        debugPrint(
          '[MaPersonnaliteScreen] Génération du texte Gemini car il n\'existe pas...',
        );
        await _regenerateGeminiText(answers, questionnaire);
      }
    }
  }

  /// Vérifie et génère le texte Gemini en arrière-plan sans bloquer l'UI
  Future<void> _checkAndRegeneratePersonalityTextInBackground() async {
    // Si le texte Gemini existe déjà, ne pas régénérer
    if (_geminiPersonalityText != null && _geminiPersonalityText!.isNotEmpty) {
      debugPrint(
        '[MaPersonnaliteScreen] Texte Gemini déjà existant, pas de régénération',
      );
      return;
    }

    // Si pas de réponses, ne pas générer
    // Si déjà en cours de génération, ne pas relancer
    if (_isGeneratingGemini) {
      debugPrint('[MaPersonnaliteScreen] Génération déjà en cours');
      return;
    }

    debugPrint(
      '[MaPersonnaliteScreen] Génération automatique du texte Gemini en arrière-plan...',
    );

    try {
      final answers = await UserService.getProfileAnswers();
      Questionnaire? questionnaire;
      try {
        questionnaire = await UserService.getProfileQuestionnaire();
      } catch (_) {
        questionnaire = null;
      }

      if (answers.isEmpty) {
        debugPrint(
          '[MaPersonnaliteScreen] Pas de réponses au questionnaire, pas de génération',
        );
        return;
      }
      if (questionnaire != null) {
        // Appeler la génération sans bloquer (comme avant)
        await _regenerateGeminiText(answers, questionnaire);
      }
    } catch (e) {
      debugPrint('[MaPersonnaliteScreen] Erreur génération automatique: $e');
    }
  }

  /// Régénère le texte de personnalité depuis les réponses
  Future<void> _regeneratePersonalityText(
    List<Map<String, dynamic>> answers,
    Questionnaire questionnaire,
  ) async {
    if (answers.isEmpty) return;

    final questionsById = <String, Question>{};
    for (final q in questionnaire.questions ?? []) {
      questionsById[q.id] = q;
    }

    final parts = <String>[];
    for (final answer in answers) {
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choiceId = answer['choice']?.toString().trim() ?? '';

      String text = '';

      // Essayer d'abord answer_text
      if (answerText.isNotEmpty) {
        text = answerText;
      }
      // Sinon, essayer de résoudre le texte du choix depuis le questionnaire
      else if (choiceId.isNotEmpty) {
        final question = questionsById[questionId];
        if (question != null) {
          for (final choice in question.choices ?? []) {
            if (choice.id == choiceId) {
              text = choice.text.trim();
              break;
            }
          }
        }
        if (text.isEmpty) {
          text = choiceId;
        }
      }

      if (text.isNotEmpty) {
        parts.add(text);
      }
    }

    final personalityText = parts.join('; ');
    if (personalityText.isNotEmpty) {
      try {
        await UserService.updateProfile({'interest': personalityText});
        debugPrint(
          '[MaPersonnaliteScreen] Texte de personnalité régénéré: $personalityText',
        );
      } catch (e) {
        debugPrint('[MaPersonnaliteScreen] Erreur régénération: $e');
      }
    }
  }

  /// Vérifie si un texte ressemble à un ID (contient des caractères hex ou des patterns d'ID)
  bool _isLikelyId(String text) {
    if (text.isEmpty) return false;
    // Pattern pour détecter les IDs: contient des caractères hex ou des patterns comme p3c1, _c, etc.
    final idPattern = RegExp(
      r'^[a-f0-9]{10,}$|^[a-zA-Z0-9]{8,}_[a-zA-Z0-9]+$|^p\d+c\d+$',
    );
    if (idPattern.hasMatch(text)) return true;
    // Si le texte contient "_c" et des chiffres, c'est probablement un ID
    if (text.contains('_c') && text.length > 8) return true;
    // Si le texte est très long et contient des underscores, c'est probablement un ID
    if (text.length > 15 && text.contains('_')) return true;
    return false;
  }

  /// Résout le texte de la réponse en utilisant le questionnaire
  String _resolveAnswerText(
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

    // Dernier recours: retourner l'answer_text tel quel (même si c'est un ID)
    return answerText.isNotEmpty ? answerText : choiceId;
  }

  String _generatePersonalitySummary(List<Map<String, dynamic>> answers) {
    if (answers.isEmpty) {
      return 'Vous n\'avez pas encore repondu au questionnaire.';
    }

    int romanticCount = 0;
    int socialCount = 0;
    int emotionalCount = 0;
    int funCount = 0;
    int valuesCount = 0;

    // Charger le questionnaire pour résoudre les IDs
    Questionnaire? questionnaire;
    UserService.getProfileQuestionnaire()
        .then((q) {
          questionnaire = q;
        })
        .catchError((_) {
          // Ignorer les erreurs
        });

    for (int i = 0; i < answers.length; i++) {
      final answer = answers[i];

      // Résoudre le texte de la réponse en utilisant le questionnaire
      final resolvedText = _resolveAnswerTextWithQuestionnaire(
        answer,
        questionnaire,
      );

      if (resolvedText.isEmpty || _isLikelyId(resolvedText)) continue;

      final questionIndex = i % 5;
      switch (questionIndex) {
        case 0:
          romanticCount++;
          break;
        case 1:
          socialCount++;
          break;
        case 2:
          emotionalCount++;
          break;
        case 3:
          funCount++;
          break;
        case 4:
          valuesCount++;
          break;
      }
    }

    String summary = '';

    final Map<String, int> categories = {
      'Romantique': romanticCount,
      'Social': socialCount,
      'Emotionnel': emotionalCount,
      'Fun': funCount,
      'Valeurs': valuesCount,
    };

    final sortedCategories = categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (sortedCategories.first.value > 0) {
      summary = 'Votre profil montre que vous etes ';

      switch (sortedCategories.first.key) {
        case 'Romantique':
          summary +=
              'une personne tres romantique et idealiste dans les relations. ';
          break;
        case 'Social':
          summary +=
              'une personne sociable et orientee vers les connections humaines. ';
          break;
        case 'Emotionnel':
          summary +=
              'une personne sensible et attachee aux emotions profondes. ';
          break;
        case 'Fun':
          summary +=
              'une personne joyeuse qui aime s\'amuser et profiter de la vie. ';
          break;
        case 'Valeurs':
          summary += 'une personne guidee par ses valeurs et ses principes. ';
          break;
      }
    }

    if (sortedCategories.length > 1 && sortedCategories[1].value > 0) {
      switch (sortedCategories[1].key) {
        case 'Romantique':
          summary +=
              'Vous appreciez les gestes romantiques et l\'attention dans un couple.';
          break;
        case 'Social':
          summary +=
              'Vous preferez les relations authentiques et les conversations profondes.';
          break;
        case 'Emotionnel':
          summary +=
              'Vous etes a l\'ecoute de vos emotions et de celles de votre partenaire.';
          break;
        case 'Fun':
          summary += 'Vous aimez rire et passer du bon temps ensemble.';
          break;
        case 'Valeurs':
          summary += 'L\'honnetete et la loyaute sont importantes pour vous.';
          break;
      }
    }

    if (summary.isEmpty) {
      summary =
          'Completez votre questionnaire pour decouvrir votre personnalite.';
    }

    return summary;
  }

  List<Map<String, String>> _buildQuestionAnswerPairs({
    required Questionnaire? questionnaire,
    required List<Map<String, dynamic>> answers,
  }) {
    if (answers.isEmpty) return const [];

    final questionsById = <String, Question>{
      for (final q in questionnaire?.questions ?? const <Question>[]) q.id: q,
    };

    final items = <Map<String, String>>[];
    for (int i = 0; i < answers.length; i++) {
      final answer = answers[i];
      final questionId = (answer['question'] ?? '').toString().trim();
      final question = questionsById[questionId];

      // Utiliser la méthode de résolution qui vérifie les IDs
      final resolvedAnswer = _resolveAnswerTextWithQuestionnaire(
        answer,
        questionnaire,
      );

      // Ignorer les réponses vides ou qui ressemblent à des IDs
      if (resolvedAnswer.isEmpty || _isLikelyId(resolvedAnswer)) continue;

      final questionText = (question?.text ?? '').toString().trim();
      final resolvedQuestion = questionText.isNotEmpty
          ? questionText
          : 'Question ${i + 1}';

      items.add({'question': resolvedQuestion, 'answer': resolvedAnswer});
    }

    return items;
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
    // Important: keep the exact question order used by the questionnaire UI.
    // The admin placeholders (1), (2), ... are expected to match that order.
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
      final question = questionById[qid];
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

  void _editProfile() {
    Navigator.pushNamed(context, '/user-questions');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 0,
        title: Text(
          'Ma Personnalite',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.edit_rounded, color: Colors.white),
            onPressed: _editProfile,
            tooltip: 'Modifier le questionnaire',
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  SizedBox(height: 20),
                  _buildProfileHeader(),
                  SizedBox(height: 30),
                  _buildPersonalitySummary(),
                  SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildProfileHeader() {
    final resolvedUrl = _resolveAvatarUrl(_profileImageUrl);
    final initial = _userName != null && _userName!.isNotEmpty
        ? _userName![0].toUpperCase()
        : 'U';

    return Column(
      children: [
        Stack(
          children: [
            Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.primary, AppColors.primaryDark],
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withOpacity(0.3),
                    blurRadius: 20,
                    offset: Offset(0, 10),
                  ),
                ],
                border: Border.all(color: Colors.white, width: 4),
              ),
              child: Container(
                margin: EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
                child: ClipOval(
                  child: resolvedUrl != null
                      ? Image.network(
                          resolvedUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _buildDefaultAvatar(initial),
                        )
                      : _buildDefaultAvatar(initial),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 20),
        Text(
          _userName?.isNotEmpty == true ? _userName! : 'Utilisateur',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.primaryDark,
          ),
        ),
      ],
    );
  }

  Widget _buildDefaultAvatar(String initial) {
    return Container(
      color: AppColors.primary,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: 60,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildPersonalitySummary() {
    final displayText = _geminiPersonalityText?.trim();
    final hasAiText = displayText != null && displayText.isNotEmpty;

    return Container(
      width: double.infinity,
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
                  'Découvrez votre Personnalité',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              if (_isGeneratingGemini)
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppColors.primary,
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
            child: hasAiText
                ? Text(
                    displayText,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.black87,
                      height: 1.5,
                    ),
                  )
                : Row(
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.primary,
                          ),
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _isGeneratingGemini
                              ? 'Generation du texte IA en cours...'
                              : 'Preparation du texte IA...',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.black87,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (_questionAnswerPairs.isNotEmpty) ...[
            SizedBox(height: 12),
            Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green.withOpacity(0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: Colors.green,
                      size: 16,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '${_questionAnswerPairs.length} reponses enregistrees',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.green.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          SizedBox(height: 16),
          _buildQuestionAnswersSection(),
        ],
      ),
    );
  }

  Widget _buildQuestionAnswersSection() {
    if (_questionAnswerPairs.isEmpty) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.8),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          'Aucune reponse detaillee disponible pour le moment.',
          style: TextStyle(color: Colors.black54),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Vos reponses au questionnaire',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
          SizedBox(height: 12),
          ..._questionAnswerPairs.asMap().entries.map((entry) {
            final index = entry.key;
            final pair = entry.value;
            final question = pair['question'] ?? 'Question ${index + 1}';
            final answer = pair['answer'] ?? '';

            return Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Afficher la question reformulée
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          question,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  // Afficher la réponse
                  Padding(
                    padding: EdgeInsets.only(left: 32),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.arrow_forward,
                          size: 16,
                          color: AppColors.primary.withOpacity(0.6),
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            answer,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.black87,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Ajouter un séparateur entre les questions (sauf la dernière)
                  if (index < _questionAnswerPairs.length - 1)
                    Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Divider(
                        height: 1,
                        color: AppColors.primary.withOpacity(0.1),
                      ),
                    ),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }
}
