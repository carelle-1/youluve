import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../models/social.dart';
import '../models/questionnaire.dart';
import '../services/user_service.dart';
import '../services/firestore_social_service.dart';
import '../services/gemini_service.dart';
import 'home_screen.dart' show PublicProfileScreen;

/// Écran affichant la personnalité d'un autre utilisateur
/// S'affiche avant les publications lorsque les utilisateurs sont amis
class UserPersonnaliteScreen extends StatefulWidget {
  final UserSummary user;
  
  const UserPersonnaliteScreen({
    super.key, 
    required this.user
  });

  @override
  State<UserPersonnaliteScreen> createState() => _UserPersonnaliteScreenState();
}
class _UserPersonnaliteScreenState extends State<UserPersonnaliteScreen> {
  late String? _userName;
  late String? _profileImageUrl;
  late String? _interest;
  String? _geminiPersonalityText; // Texte généré par Gemini
  bool _loading = true;
  List<Map<String, String>> _questionAnswerPairs = [];
  bool _showQuestionAnswers = false; // Toggle pour afficher/masquer les détails
  List<String> _renderedPersonalityLines = [];
  List<Map<String, dynamic>> _answers = [];
  Questionnaire? _questionnaire;
  Map<String, dynamic> _template = {};

  @override
  void initState() {
    super.initState();
    _userName = '${widget.user.firstName} ${widget.user.lastName}'.trim();
    _profileImageUrl = widget.user.profileImageUrl;
    _interest = widget.user.interest;
    _geminiPersonalityText = widget.user.geminiPersonalityText; // Récupérer le texte Gemini
    debugPrint('[UserPersonnaliteScreen] Interest initial depuis widget.user: ${widget.user.interest}');
    debugPrint('[UserPersonnaliteScreen] Gemini personalityText initial depuis widget.user: ${widget.user.geminiPersonalityText}');
    _loadUserPersonalityData();
  }

  Future<void> _loadUserPersonalityData() async {
    debugPrint('[UserPersonnaliteScreen] Chargement personnalité pour userId: ${widget.user.id}, uid: ${widget.user.uid}');
    
    // Récupérer le questionnaire pour résoudre les IDs en texte
    try {
      _questionnaire = await UserService.getProfileQuestionnaire();
      debugPrint('[UserPersonnaliteScreen] Questionnaire récupéré: ${_questionnaire?.questions?.length ?? 0} questions');
    } catch (e) {
      debugPrint('[UserPersonnaliteScreen] Erreur récupération questionnaire: $e');
      _questionnaire = null;
    }
    
    // Récupérer le template de personnalité
    try {
      _template = await UserService.getPersonalityTemplate();
      debugPrint('[UserPersonnaliteScreen] Template récupéré: ${_template.keys.toList()}');
    } catch (e) {
      debugPrint('[UserPersonnaliteScreen] Erreur récupération template: $e');
      _template = {};
    }
    
    // Vérifier d'abord si on a déjà l'intérêt depuis le widget.user
    final initialInterest = widget.user.interest;
    if (initialInterest != null && initialInterest.isNotEmpty) {
      debugPrint('[UserPersonnaliteScreen] Interest déjà disponible depuis widget.user: $initialInterest');
    }
    
    try {
      // Récupérer d'abord le profil par userId pour obtenir l'UID Firebase si nécessaire
      debugPrint('[UserPersonnaliteScreen] Recherche du profil par userId: ${widget.user.id}');
      final firestoreProfile = await FirestoreSocialService.getUserProfileById(widget.user.id);
      debugPrint('[UserPersonnaliteScreen] Profil Firestore: ${firestoreProfile != null}');
      
      String? userUid = widget.user.uid;
      
      // Si l'UID n'est pas disponible, essayer de le récupérer depuis Firestore
      if ((userUid == null || userUid.isEmpty) && firestoreProfile != null) {
        userUid = firestoreProfile['uid']?.toString();
        debugPrint('[UserPersonnaliteScreen] UID récupéré depuis Firestore: $userUid');
      }
      
      // Récupérer les réponses pour le rendu du template
      List<Map<String, dynamic>> answers = [];
      if (userUid != null && userUid.isNotEmpty) {
        answers = await FirestoreSocialService.getUserProfileAnswersByUid(userUid);
      }
      if (answers.isEmpty) {
        answers = await FirestoreSocialService.getUserProfileAnswers(widget.user.id);
      }
      _answers = answers;
      
      // Générer les lignes rendues du template
      _generateRenderedLines();
      
      // Générer les paires questions-réponses pour l'affichage détaillé
      _generateQuestionAnswerPairs();
      
      // Priorité 1: Vérifier d'abord le texte Gemini dans le profil Firestore
      bool foundGemini = false;
      if (firestoreProfile != null) {
        // Chercher personality_gemini en priorité
        if (firestoreProfile.containsKey('personality_gemini')) {
          final geminiValue = firestoreProfile['personality_gemini']?.toString().trim();
          if (geminiValue != null && geminiValue.isNotEmpty && !_containsIds(geminiValue)) {
            debugPrint('[UserPersonnaliteScreen] Texte Gemini trouvé dans Firestore: $geminiValue');
            setState(() {
              _geminiPersonalityText = geminiValue;
            });
            foundGemini = true;
          }
        }
      }
      
      // Priorité 1b: Si pas encore trouvé, chercher dans widget.user.geminiPersonalityText
      if (!foundGemini && widget.user.geminiPersonalityText != null && widget.user.geminiPersonalityText!.isNotEmpty) {
        final geminiValue = widget.user.geminiPersonalityText!.trim();
        if (!_containsIds(geminiValue)) {
          debugPrint('[UserPersonnaliteScreen] Texte Gemini trouvé dans widget.user: $geminiValue');
          setState(() {
            _geminiPersonalityText = geminiValue;
          });
          foundGemini = true;
        }
      }
      
      // Priorité 2: Vérifier le champ 'interest' ou 'personality_text' directement dans le profil Firestore
      bool foundInterest = false;
      if (firestoreProfile != null) {
        final interestKeys = [
          'interest',
          'personality_text',
          'interests',
          'center_of_interest',
          'centre_of_interest',
          'personality',
        ];
        for (final key in interestKeys) {
          if (firestoreProfile.containsKey(key)) {
            final value = firestoreProfile[key]?.toString().trim();
            if (value != null && value.isNotEmpty) {
              debugPrint('[UserPersonnaliteScreen] Interest trouvé directement dans le profil Firestore: $value');
              // Vérifier si le texte contient des IDs (corrompu)
              if (_containsIds(value)) {
                debugPrint('[UserPersonnaliteScreen] Interest contient des IDs, tentative de résolution...');
                // Essayer de résoudre via les réponses
                final resolvedText = await _resolveInterestFromAnswers(userUid, _questionnaire);
                if (resolvedText != null && resolvedText.isNotEmpty) {
                  setState(() {
                    _interest = resolvedText;
                  });
                  foundInterest = true;
                  break;
                }
              } else {
                setState(() {
                  _interest = value;
                });
                foundInterest = true;
                break;
              }
            }
          }
        }
      }
      
      // Priorité 1bis: Si l'intérêt n'est pas trouvé dans Firestore mais existe dans widget.user, l'utiliser
      if (!foundInterest && initialInterest != null && initialInterest.isNotEmpty) {
        debugPrint('[UserPersonnaliteScreen] Utilisation de linterest depuis widget.user: $initialInterest');
        // Vérifier si le texte contient des IDs
        if (_containsIds(initialInterest)) {
          debugPrint('[UserPersonnaliteScreen] Interest de widget.user contient des IDs, résolution...');
          final resolvedText = await _resolveInterestFromAnswers(userUid, _questionnaire);
          if (resolvedText != null && resolvedText.isNotEmpty) {
            setState(() {
              _interest = resolvedText;
            });
          } else {
            setState(() {
              _interest = initialInterest;
            });
          }
        } else {
          setState(() {
            _interest = initialInterest;
          });
        }
        foundInterest = true;
      }
      
      // Priorité 2: Essayer avec l'UID Firebase si disponible et si interest pas encore trouvé
      if ((_interest == null || _interest!.isEmpty) && userUid != null && userUid.isNotEmpty) {
        debugPrint('[UserPersonnaliteScreen] Tentative récupération par UID Firebase: $userUid');
        
        // Récupérer directement les réponses par UID
        final profileAnswersByUid = await FirestoreSocialService.getUserProfileAnswersByUid(userUid);
        debugPrint('[UserPersonnaliteScreen] Réponses par UID: ${profileAnswersByUid.length}');
        
        if (profileAnswersByUid.isNotEmpty && mounted) {
          final personalityText = _generatePersonalityTextWithQuestionnaire(profileAnswersByUid, _questionnaire);
          debugPrint('[UserPersonnaliteScreen] Texte personnalité (par UID): $personalityText');
          if (personalityText.isNotEmpty) {
            setState(() {
              _interest = personalityText;
            });
            foundInterest = true;
          }
        }
        
        // Récupérer le profil complet par UID pour avoir le champ interest
        if (!foundInterest && (_interest == null || _interest!.isEmpty)) {
          final profileByUid = await FirestoreSocialService.getUserProfileByUid(userUid);
          debugPrint('[UserPersonnaliteScreen] Profil par UID: ${profileByUid != null}');
          
          if (profileByUid != null && mounted) {
            debugPrint('[UserPersonnaliteScreen] Clés du profil par UID: ${profileByUid.keys.toList()}');
            
            // Chercher le champ interest
            final interestKeys = [
              'interest',
              'personality_text',
              'interests',
              'center_of_interest',
              'centre_of_interest',
              'personality',
            ];
            for (final key in interestKeys) {
              if (profileByUid.containsKey(key)) {
                final value = profileByUid[key]?.toString().trim();
                if (value != null && value.isNotEmpty) {
                  if (!_containsIds(value)) {
                    setState(() {
                      _interest = value;
                    });
                    debugPrint('[UserPersonnaliteScreen] Interest trouvé par UID: $value');
                    foundInterest = true;
                    break;
                  }
                }
              }
            }
            
            // Vérifier aussi career/religion
            if (!foundInterest && (_interest == null || _interest!.isEmpty)) {
              final career = profileByUid['career']?.toString().trim() ?? '';
              final religion = profileByUid['religion']?.toString().trim() ?? '';
              if (career.isNotEmpty || religion.isNotEmpty) {
                final parts = <String>[];
                if (career.isNotEmpty) parts.add('Carrière: $career');
                if (religion.isNotEmpty) parts.add('Religion: $religion');
                setState(() {
                  _interest = parts.join('; ');
                });
                foundInterest = true;
              }
            }
          }
        }
      }
      
      // Fallback: essayer avec l'ID de base de données directement
      if (_interest == null || _interest!.isEmpty) {
        debugPrint('[UserPersonnaliteScreen] Fallback: utilisation du profil Firestore obtenu par userId');
        
        // Si toujours vide, essayer via les réponses du profil
        final profileAnswers = await FirestoreSocialService.getUserProfileAnswers(widget.user.id);
        debugPrint('[UserPersonnaliteScreen] Réponses par userId: ${profileAnswers.length}');
        
        if (profileAnswers.isNotEmpty && mounted) {
          final personalityText = _generatePersonalityTextWithQuestionnaire(profileAnswers, _questionnaire);
          debugPrint('[UserPersonnaliteScreen] Texte personnalité (par userId): $personalityText');
          if (personalityText.isNotEmpty) {
            setState(() {
              _interest = personalityText;
            });
            foundInterest = true;
          }
        }
      }
      
      // En dernier recours, essayer depuis l'API
      if (_interest == null || _interest!.isEmpty) {
        debugPrint('[UserPersonnaliteScreen] Fallback final: essai API...');
        try {
          final userProfile = await UserService.getUserProfile(widget.user.id);
          if (userProfile != null && mounted) {
            debugPrint('[UserPersonnaliteScreen] Profil API: ${userProfile.keys.toList()}');
            final interestKeys = [
              'interest',
              'interests',
              'center_of_interest',
              'centre_of_interest',
              'personality_text',
              'personality',
            ];
            for (final key in interestKeys) {
              if (userProfile.containsKey(key)) {
                final value = userProfile[key]?.toString().trim();
                if (value != null && value.isNotEmpty) {
                  if (!_containsIds(value)) {
                    setState(() {
                      _interest = value;
                    });
                    debugPrint('[UserPersonnaliteScreen] Interest trouvé par API: $value');
                    foundInterest = true;
                    break;
                  }
                }
              }
            }
            
            if (!foundInterest && (_interest == null || _interest!.isEmpty)) {
              final career = userProfile['career']?.toString().trim() ?? '';
              final religion = userProfile['religion']?.toString().trim() ?? '';
              if (career.isNotEmpty || religion.isNotEmpty) {
                final parts = <String>[];
                if (career.isNotEmpty) parts.add('Carrière: $career');
                if (religion.isNotEmpty) parts.add('Religion: $religion');
                setState(() {
                  _interest = parts.join('; ');
                });
                foundInterest = true;
              }
            }
          }
        } catch (e) {
          debugPrint('[UserPersonnaliteScreen] Erreur API: $e');
        }
      }
    } catch (e) {
      debugPrint('Erreur chargement personnalité utilisateur: $e');
    }
    
    debugPrint('[UserPersonnaliteScreen] Intérêt final: $_interest');
    debugPrint('[UserPersonnaliteScreen] Lignes rendues: ${_renderedPersonalityLines.length}');
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }
  
  /// Génère les lignes rendues du template de personnalité
  void _generateRenderedLines() {
    if (_answers.isEmpty) {
      _renderedPersonalityLines = [];
      return;
    }
    
    // Construire les réponses par numéro de question
    final answersByNumber = _answersByQuestionNumber();
    
    // Récupérer les lignes du template
    final configuredLines = ((_template['lines'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    
    // Rendre les lignes du template
    _renderedPersonalityLines = _renderTemplateLines(
      lines: configuredLines,
      answersByNumber: answersByNumber,
    );
    
    debugPrint('[UserPersonnaliteScreen] Lignes rendues: $_renderedPersonalityLines');
  }
  
  /// Génère les paires questions-réponses pour l'affichage détaillé
  void _generateQuestionAnswerPairs() {
    if (_answers.isEmpty || _questionnaire == null) {
      _questionAnswerPairs = [];
      return;
    }
    
    final questionsById = <String, Question>{};
    for (final q in _questionnaire?.questions ?? const <Question>[]) {
      questionsById[q.id] = q;
    }
    
    final items = <Map<String, String>>[];
    for (int i = 0; i < _answers.length; i++) {
      final answer = _answers[i];
      final questionId = (answer['question'] ?? '').toString().trim();
      final question = questionsById[questionId];
      
      // Résoudre le texte de la réponse
      final resolvedAnswer = _resolveAnswerTextWithQuestionnaire(answer, _questionnaire);
      
      // Ignorer les réponses vides ou qui ressemblent à des IDs
      if (resolvedAnswer.isEmpty || _isLikelyId(resolvedAnswer)) continue;
      
      final questionText = (question?.text ?? '').toString().trim();
      final resolvedQuestion = questionText.isNotEmpty
          ? questionText
          : 'Question ${i + 1}';
      
      items.add({'question': resolvedQuestion, 'answer': resolvedAnswer});
    }
    
    _questionAnswerPairs = items;
    debugPrint('[UserPersonnaliteScreen] QuestionAnswerPairs générés: ${_questionAnswerPairs.length} paires');
  }
  
  /// Map les réponses par numéro de question
  Map<int, String> _answersByQuestionNumber() {
    if (_answers.isEmpty || _questionnaire == null) return {};
    
    final questions = [...(_questionnaire?.questions ?? const <Question>[])];
    
    final questionToNumber = <String, int>{};
    for (int i = 0; i < questions.length; i++) {
      questionToNumber[questions[i].id] = i + 1;
    }
    
    final questionById = <String, Question>{for (final q in questions) q.id: q};
    
    final result = <int, String>{};
    for (final answer in _answers) {
      final qid = (answer['question'] ?? '').toString().trim();
      if (qid.isEmpty) continue;
      final number = questionToNumber[qid];
      if (number == null) continue;
      final question = questionById[qid];
      final resolved = _resolveAnswerTextWithQuestionnaire(answer, _questionnaire);
      if (resolved.isEmpty || _isLikelyId(resolved)) continue;
      result[number] = resolved;
    }
    
    return result;
  }
  
  /// Rend les lignes du template en remplaçant les marqueurs (N) par les réponses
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
  
  /// Vérifie si un texte ressemble à un ID (contient des caractères hex ou des patterns d'ID)
  bool _isLikelyId(String text) {
    if (text.isEmpty) return false;
    // Pattern pour détecter les IDs: contient des caractères hex ou des patterns comme p3c1, _c, etc.
    final idPattern = RegExp(r'^[a-f0-9]{10,}$|^[a-zA-Z0-9]{8,}_[a-zA-Z0-9]+$|^p\d+c\d+$');
    if (idPattern.hasMatch(text)) return true;
    // Si le texte contient "_c" et des chiffres, c'est probablement un ID
    if (text.contains('_c') && text.length > 8) return true;
    // Si le texte est très long et contient des underscores, c'est probablement un ID
    if (text.length > 15 && text.contains('_')) return true;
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
  
  /// Vérifie si le texte contient des IDs (pattern typique: IDs avec _c ou _ à l'intérieur)
  bool _containsIds(String text) {
    // Pattern pour détecter les IDs Firestore: contient _c, _p, etc. et a plus de 10 caractères
    final idPattern = RegExp(r'[a-zA-Z0-9]{10,}_[a-zA-Z0-9]+');
    if (idPattern.hasMatch(text)) return true;
    
    // Pattern pour détecter les IDs simples comme "p3c1", "p2c2", etc.
    final simpleIdPattern = RegExp(r'p\d+c\d+');
    if (simpleIdPattern.hasMatch(text)) return true;
    
    // Si le texte contient plusieurs "_" et ressemble à des IDs concaténés
    if (text.contains(';')) {
      final parts = text.split(';');
      for (final part in parts) {
        final trimmed = part.trim();
        if (trimmed.contains('_') && trimmed.length > 5) {
          return true;
        }
      }
    }
    
    return false;
  }
  
  /// Résout l'intérêt depuis les réponses en utilisant le questionnaire
  Future<String?> _resolveInterestFromAnswers(String? userUid, Questionnaire? questionnaire) async {
    if (questionnaire == null) return null;
    
    try {
      List<Map<String, dynamic>> answers = [];
      
      // Essayer de récupérer les réponses par UID
      if (userUid != null && userUid.isNotEmpty) {
        answers = await FirestoreSocialService.getUserProfileAnswersByUid(userUid);
      }
      
      // Si pas de réponses par UID, essayer par userId
      if (answers.isEmpty) {
        answers = await FirestoreSocialService.getUserProfileAnswers(widget.user.id);
      }
      
      if (answers.isEmpty) return null;
      
      debugPrint('[_resolveInterestFromAnswers] ${answers.length} réponses trouvées');
      
      final text = _generatePersonalityTextWithQuestionnaire(answers, questionnaire);
      if (text.isNotEmpty) {
        debugPrint('[_resolveInterestFromAnswers] Texte résolu: $text');
        return text;
      }
    } catch (e) {
      debugPrint('[_resolveInterestFromAnswers] Erreur: $e');
    }
    
    return null;
  }
  
  // Génère un texte de personnalité à partir des réponses du profil
  // Reformule les questions avant les réponses pour plus de lisibilité
  String _generatePersonalityText(List<Map<String, dynamic>> answers) {
    if (answers.isEmpty) return '';
    
    final parts = <String>[];
    for (int i = 0; i < answers.length; i++) {
      final answer = answers[i];
      // Priorité à answer_text qui contient le texte lisible (nom du choix ou réponse texte)
      // choice contient l'ID du choix mais n'est plus utilisé pour l'affichage
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choice = answer['choice']?.toString().trim() ?? '';
      
      // Utiliser answer_text en priorité car il contient le texte lisible
      String text = answerText.isNotEmpty ? answerText : choice;
      if (text.isNotEmpty && !_isLikelyId(text)) {
        // Afficher juste la réponse car on n'a pas accès au questionnaire ici
        parts.add(text);
      }
    }
    
    return parts.join('\n\n');
  }
  

  /// Génère un texte de personnalité en utilisant le questionnaire pour résoudre les IDs
  /// Reformule les questions avant les réponses pour plus de lisibilité
  String _generatePersonalityTextWithQuestionnaire(
    List<Map<String, dynamic>> answers,
    Questionnaire? questionnaire,
  ) {
    if (answers.isEmpty) return '';
    
    // Créer une map des questions par ID pour résolution rapide
    final questionsById = <String, Question>{};
    if (questionnaire?.questions != null) {
      for (final q in questionnaire!.questions!) {
        questionsById[q.id] = q;
      }
    }
    
    final parts = <String>[];
    for (final answer in answers) {
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choiceId = answer['choice']?.toString().trim() ?? '';
      
      String text = '';
      
      // 1. Essayer d'abord answer_text (texte lisible) - vérifier que ce n'est pas un ID
      if (answerText.isNotEmpty && !_isLikelyId(answerText)) {
        text = answerText;
      }
      // 2. Sinon, essayer de résoudre le texte du choix depuis le questionnaire
      else if (choiceId.isNotEmpty && questionnaire != null) {
        final question = questionsById[questionId];
        if (question != null && question.choices != null) {
          for (final choice in question.choices!) {
            if (choice.id == choiceId) {
              text = choice.text.trim();
              break;
            }
          }
        }
        // Si le texte n'a pas pu être résolu et que choiceId n'est pas un ID, l'utiliser
        if (text.isEmpty && !_isLikelyId(choiceId)) {
          text = choiceId;
        }
      }
      // 3. Dernier recours: utiliser l'ID du choix seulement si ce n'est pas un ID
      else if (choiceId.isNotEmpty && !_isLikelyId(choiceId)) {
        text = choiceId;
      }
      
      if (text.isNotEmpty && !_isLikelyId(text)) {
        // Reformuler la question avant la réponse
        final question = questionsById[questionId];
        if (question != null) {
          final questionText = question.text.trim();
          // Reformuler la question de manière naturelle
          parts.add('$questionText: $text');
        } else {
          parts.add(text);
        }
      }
    }
    
    return parts.join('\n\n');
  }
  
  // Récupère le profil utilisateur depuis l'API Django
  Future<Map<String, dynamic>?> _getUserProfileFromApi(int userId) async {
    try {
      debugPrint('[UserPersonnaliteScreen] Récupération du profil depuis l\'API pour userId: $userId');
      final profile = await UserService.getUserProfile(userId);
      debugPrint('[UserPersonnaliteScreen] Profil API récupéré: ${profile != null}');
      return profile;
    } catch (e) {
      debugPrint('[UserPersonnaliteScreen] Erreur récupération profil API: $e');
      return null;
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
    // Return URL directly for now - assume it's already a proper URL
    return rel;
  }

  @override
  Widget build(BuildContext context) {
    final displayName = _userName?.isNotEmpty == true ? _userName! : 'Utilisateur';
    
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        elevation: 0,
        title: Text(
          'Personnalité de $displayName',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  SizedBox(height: 20),
                  _buildProfileHeader(displayName),
                  SizedBox(height: 30),
                  _buildPersonalitySection(displayName),
                  SizedBox(height: 24),
                  _buildPublicationsButton(),
                  SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildProfileHeader(String displayName) {
    final resolvedUrl = _resolveAvatarUrl(_profileImageUrl);
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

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
                  child: resolvedUrl != null && resolvedUrl.isNotEmpty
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
          displayName,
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

  Widget _buildPersonalitySection(String displayName) {
    final hasInterest = _interest != null && _interest!.isNotEmpty;
    final hasRenderedLines = _renderedPersonalityLines.isNotEmpty;
    final hasGeminiText = _geminiPersonalityText != null && _geminiPersonalityText!.isNotEmpty;
    final firstName = displayName.split(' ').first;
    final hasProfile = hasInterest || hasRenderedLines || hasGeminiText;
    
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
                  'Profil de Personnalité',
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
            child: hasProfile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Afficher le texte Gemini en priorité
                      if (hasGeminiText)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Badge pour indiquer que le texte est généré par IA
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              margin: EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.blue.withOpacity(0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_awesome,
                                    color: Colors.blue,
                                    size: 14,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Généré par IA',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.blue.shade700,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _geminiPersonalityText!,
                              style: TextStyle(
                                fontSize: 15,
                                color: Colors.black87,
                                height: 1.5,
                              ),
                            ),
                          ],
                        )
                      // Sinon afficher les lignes rendues du template
                      else if (hasRenderedLines)
                        Text(
                          _renderedPersonalityLines.join(' '),
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.black87,
                            height: 1.5,
                          ),
                        )
                      // Sinon afficher le texte brut
                      else if (hasInterest)
                        Text(
                          _parseInterestText(_interest!),
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.black87,
                            height: 1.5,
                          ),
                        ),
                    ],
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
          Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: hasProfile
                    ? Colors.green.withOpacity(0.1)
                    : Colors.orange.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: hasProfile
                      ? Colors.green.withOpacity(0.3)
                      : Colors.orange.withOpacity(0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    hasProfile
                        ? Icons.check_circle_rounded
                        : Icons.pending_outlined,
                    color: hasProfile ? Colors.green : Colors.orange,
                    size: 16,
                  ),
                  SizedBox(width: 6),
                  Text(
                    hasProfile ? 'Profil complet' : 'Profil en attente',
                    style: TextStyle(
                      fontSize: 13,
                      color: hasProfile ? Colors.green.shade700 : Colors.orange.shade700,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 16),
          // Bouton pour afficher/masquer les détails des questions-réponses
          if (_questionAnswerPairs.isNotEmpty)
            Center(
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _showQuestionAnswers = !_showQuestionAnswers;
                  });
                },
                icon: Icon(
                  _showQuestionAnswers
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: AppColors.primary,
                ),
                label: Text(
                  _showQuestionAnswers
                      ? 'Masquer les détails'
                      : 'Voir les détails des réponses',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          // Section détaillée des questions-réponses
          if (_showQuestionAnswers && _questionAnswerPairs.isNotEmpty) ...[
            SizedBox(height: 12),
            _buildQuestionAnswersSection(),
          ],
        ],
      ),
    );
  }

  // Section détaillée des questions-réponses
  Widget _buildQuestionAnswersSection() {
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
            'Réponses au questionnaire',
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

  // Bouton pour voir les publications
  Widget _buildPublicationsButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: () {
          // Naviguer vers le profil public pour voir les publications
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => PublicProfileScreen(user: widget.user, hasMatch: true),
            ),
          );
        },
        icon: Icon(Icons.photo_library_rounded),
        label: Text('Voir les publications'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          padding: EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 5,
          shadowColor: AppColors.primary.withOpacity(0.4),
        ),
      ),
    );
  }

  String _parseInterestText(String interest) {
    // Parse the interest text which is in format: "Carrière: value; Religion: value; ..."
    final parts = interest.split(RegExp(r'[;,\n|/]'));
    final parsedParts = <String>[];
    
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isNotEmpty) {
        parsedParts.add(trimmed);
      }
    }
    
    if (parsedParts.isEmpty) {
      return interest;
    }
    
    // Afficher en un seul paragraphe (séparé par des espaces)
    return parsedParts.join(' ');
  }
}
