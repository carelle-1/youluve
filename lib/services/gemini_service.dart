import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import '../models/questionnaire.dart';

/// Service pour générer le texte de personnalité en utilisant l'API Gemini
class GeminiService {
  // Clé API Gemini fournie par l'utilisateur
  static const String _apiKey = 'AIzaSyCUSdRwfQClL4v9pmZnx82KSPOapX6hKZw';

  // Modèle à utiliser (gemini-pro est recommandé pour le texte)
  static const List<String> _modelCandidates = ['gemini-2.0-flash'];

  /// Génère un texte de personnalité en un paragraphe basé sur les questions et réponses
  static Future<String?> generatePersonalityText({
    required Questionnaire questionnaire,
    required List<Map<String, dynamic>> answers,
    String? userName,
    String? gender,
  }) async {
    if (answers.isEmpty) {
      return null;
    }

    try {
      final prompt = _buildPrompt(questionnaire, answers, userName, gender);
      debugPrint('[GeminiService] Prompt généré: $prompt');

      final content = Content.text(prompt);
      for (final modelName in _modelCandidates) {
        try {
          final model = GenerativeModel(model: modelName, apiKey: _apiKey);
          final response = await model
              .generateContent([content])
              .timeout(const Duration(seconds: 12));

          if (response.text != null && response.text!.trim().isNotEmpty) {
            final generatedText = response.text!.trim();
            debugPrint('[GeminiService] Texte généré avec succès ($modelName)');
            return generatedText;
          }
        } catch (e) {
          debugPrint('[GeminiService] Echec modele $modelName: $e');
        }
      }

      debugPrint(
        '[GeminiService] Réponse vide de Gemini (tous les modèles ont échoué)',
      );
      return null;
    } catch (e) {
      debugPrint('[GeminiService] Erreur lors de la génération: $e');
      return null;
    }
  }

  /// Construit le prompt pour Gemini à partir des questions et réponses
  static String _buildPrompt(
    Questionnaire questionnaire,
    List<Map<String, dynamic>> answers,
    String? userName,
    String? gender,
  ) {
    final questionsById = <String, Question>{};
    for (final q in questionnaire.questions ?? []) {
      questionsById[q.id] = q;
    }

    final qaList = <String>[];
    for (final answer in answers) {
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choiceId = answer['choice']?.toString().trim() ?? '';

      String text = '';

      if (answerText.isNotEmpty) {
        text = answerText;
      } else if (choiceId.isNotEmpty) {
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

      String questionText = '';
      final question = questionsById[questionId];
      if (question != null) {
        questionText = question.text;
      }

      if (text.isNotEmpty && questionText.isNotEmpty) {
        qaList.add('Question: $questionText\nRéponse: $text');
      }
    }

    final qaContent = qaList.join('\n\n');

    final isFemale = gender == 'female';
    final subjectPronoun = isFemale ? 'elle' : 'il';
    final capitalize = isFemale ? 'Elle' : 'Il';

    final userIntro = userName != null && userName.isNotEmpty
        ? "$userName"
        : "cette personne";

    return '''
Écris un texte de présentation pour $userIntro en te faisant passer pour un ami proche.

$qaContent

IMPORTANT: $userIntro est ${isFemale ? 'une femme' : 'un homme'}.

RÈGLES ABSOLUES:
1. N'utilise JAMAIS "Vous avez répondu", "Dans le questionnaire", "Selon ses réponses"
2. Écris comme un ami qui présente son pote
3. Chaque phrase doit être différente - varie les beginnings

EXEMPLES DE REFORMULATION:

Q: "Quelle est ma plus grande peur?" R: "Être abandonné(e)"
→ "$capitalize a peur d'être abandonnée"
→ "Ce qui l'inquiète serait de se sentir seule"

Q: "Quand je suis en colère, je..." R: "Me tais"
→ "Quand $subjectPronoun est en colère, $subjectPronoun préfère se retirer dans son silence"

Q: "Je montre mon amour surtout par..." R: "Les actes"
→ "$capitalize montre son amour par des gestes concrets"

Q: "Ce qui me rend le plus heureux(se)..." R: "Les projets communs"
→ "$capitalize est comblée quand $subjectPronoun peut construire des projets à deux"

VARIATIONS DES DÉBUTS:
- "$capitalize..."
- "On remarque qu'$subjectPronoun..."
- "C'est quelqu'un qui..."
- "D'ailleurs, on sent qu'$subjectPronoun..."
- "Ce qui le/la définit bien, c'est..."

Écris UN SEUL PARAGRAPHE FLUIDE sans lister les questions. Commence directement:
''';
  }

  /// Génère un texte de personnalité alternatif quand Gemini échoue
  static String generateFallbackPersonalityText({
    required Questionnaire questionnaire,
    required List<Map<String, dynamic>> answers,
    String? userName,
    String? gender,
  }) {
    if (answers.isEmpty) {
      return 'Cette personne n\'a pas encore répondu au questionnaire de personnalité.';
    }

    final questionsById = <String, Question>{};
    for (final q in questionnaire.questions ?? []) {
      questionsById[q.id] = q;
    }

    final isFemale = gender == 'female';
    final subjectPronoun = isFemale ? 'elle' : 'il';
    final capitalizedSubjectPronoun = isFemale ? 'Elle' : 'Il';

    final reformulatedParts = <String>[];
    int index = 0;

    for (final answer in answers) {
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choiceId = answer['choice']?.toString().trim() ?? '';
      final question = questionsById[questionId];
      final questionText = question?.text ?? '';

      String answerValue = '';
      if (answerText.isNotEmpty) {
        answerValue = answerText;
      } else if (choiceId.isNotEmpty && question != null) {
        for (final choice in question.choices ?? []) {
          if (choice.id == choiceId) {
            answerValue = choice.text.trim();
            break;
          }
        }
        if (answerValue.isEmpty) {
          answerValue = choiceId;
        }
      }

      if (answerValue.isNotEmpty && questionText.isNotEmpty) {
        final reformulated = _reformulateQAAdvanced(
          questionText,
          answerValue,
          isFemale,
          index,
        );
        if (reformulated.isNotEmpty) {
          reformulatedParts.add(reformulated);
          index++;
        }
      }
    }

    if (reformulatedParts.isEmpty) {
      return 'Cette personne a répondu au questionnaire mais les réponses ne sont pas disponibles.';
    }

    final connectors = [
      'est ',
      'On sent que $subjectPronoun ',
      'D\'ailleurs, $subjectPronoun ',
      'On découvre aussi qu\'$subjectPronoun ',
      'Ce qui le/la caractérise, c\'est qu\'$subjectPronoun ',
      'Et puis, $subjectPronoun ',
      'Dans sa façon d\'être, $subjectPronoun ',
      'Ce qu\'on remarque aussi, c\'est qu\'$subjectPronoun ',
      'Quand on le/la connaît mieux, $subjectPronoun ',
    ];

    final buffer = StringBuffer();

    if (userName != null && userName.isNotEmpty) {
      buffer.write('$userName ');
    }
    buffer.write('est ');
    buffer.write(reformulatedParts[0]);

    for (int i = 1; i < reformulatedParts.length; i++) {
      final connector = connectors[i % connectors.length];
      buffer.write('. ');
      buffer.write(connector);
      buffer.write(reformulatedParts[i]);
    }
    buffer.write('.');

    return buffer.toString();
  }

  /// Reformule une question et sa réponse en phrase naturelle
  static String _reformulateQAAdvanced(
    String question,
    String answer,
    bool isFemale,
    int index,
  ) {
    if (question.isEmpty || answer.isEmpty) return '';

    String cleanAnswer = answer.trim();
    if (cleanAnswer.endsWith('.')) {
      cleanAnswer = cleanAnswer.substring(0, cleanAnswer.length - 1);
    }

    final subjectPronoun = isFemale ? 'elle' : 'il';
    final capitalize = isFemale ? 'Elle' : 'Il';

    final lowerQuestion = question.toLowerCase();
    final lowerAnswer = cleanAnswer.toLowerCase();

    // Section 1: Personnalité & Émotions

    // Question 1: Plus grande peur
    if (lowerQuestion.contains('plus grande peur') ||
        lowerQuestion.contains('plus grande crainte')) {
      if (lowerAnswer.contains('abandonn')) {
        return "a peur d'être abandonnée${isFemale ? '' : 'e'}";
      } else if (lowerAnswer.contains('échou')) {
        return "redoute l'échec dans sa vie";
      } else if (lowerAnswer.contains('famille')) {
        return "a peur de perdre sa famille";
      } else if (lowerAnswer.contains('financ')) {
        return "s'inquiète pour sa situation financière";
      }
    }

    // Question 2: Quand en colère
    if (lowerQuestion.contains('en colère') ||
        lowerQuestion.contains('colère')) {
      if (lowerAnswer.contains('tais') || lowerAnswer.contains('silenci')) {
        return "se retire dans son silence quand $subjectPronoun est en colère";
      } else if (lowerAnswer.contains('explos') ||
          lowerAnswer.contains('colère')) {
        return "a du mal à contenir sa colère";
      } else if (lowerAnswer.contains('isole')) {
        return "préfère s'isoler quand $subjectPronoun est énervé${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('discut')) {
        return "veut en parler directement quand $subjectPronoun est en colère";
      }
    }

    // Question 3: Montre son amour par
    if (lowerQuestion.contains('montre') && lowerQuestion.contains('amour')) {
      if (lowerAnswer.contains('parol')) {
        return "expr${isFemale ? 'ime' : 'e'} son amour avec des mots doux";
      } else if (lowerAnswer.contains('cadeau')) {
        return "offre des marques d'attention et des cadeaux";
      } else if (lowerAnswer.contains('acte')) {
        return "montre son amour par des gestes concrets";
      } else if (lowerAnswer.contains('temps')) {
        return "montre son amour en passant du temps de qualité";
      }
    }

    // Question 4: Plus grand défaut
    if (lowerQuestion.contains('défaut') ||
        lowerQuestion.contains('plus grand')) {
      if (lowerAnswer.contains('jalous')) {
        return "peut être${isFemale ? ' jalouse' : ' jaloux'} parfois";
      } else if (lowerAnswer.contains('orgueil')) {
        return "a un fort caractère et de l'orgueil";
      } else if (lowerAnswer.contains('impatien')) {
        return "peut être${isFemale ? ' impatiente' : ' impatient'} parfois";
      } else if (lowerAnswer.contains('silence')) {
        return "a tendance à trop se${isFemale ? '' : ''} taire";
      }
    }

    // Question 5: Rend le plus heureux
    if (lowerQuestion.contains('rend') &&
        (lowerQuestion.contains('heureux') ||
            lowerQuestion.contains('joyeux'))) {
      if (lowerAnswer.contains('attention')) {
        return "s'épanouit${isFemale ? 'e' : ''} quand on lui porte attention";
      } else if (lowerAnswer.contains('stabilité') ||
          lowerAnswer.contains('stable')) {
        return "trouve son bonheur dans la stabilité";
      } else if (lowerAnswer.contains('surprise')) {
        return "adore${isFemale ? 'e' : ''} les surprises";
      } else if (lowerAnswer.contains('projet')) {
        return "est${isFemale ? 'e' : ''} comblé${isFemale ? 'e' : ''} par les projets communs";
      }
    }

    // Question 6: Introverti/Extraverti
    if (lowerQuestion.contains('introverti') ||
        lowerQuestion.contains('extraverti') ||
        lowerQuestion.contains('ambiverti')) {
      if (lowerAnswer.contains('introverti')) {
        return "est${isFemale ? 'e' : ''} plutôt${isFemale ? '' : ''} introverti${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('extraverti')) {
        return "a un caractère extraverti et sociable";
      } else if (lowerAnswer.contains('ambiverti')) {
        return "est${isFemale ? 'e' : ''} un${isFemale ? 'e' : ''} ambiverti${isFemale ? 'e' : ''}";
      } else {
        return "dépend${isFemale ? '' : ''} du contexte pour s'ouvrir aux autres";
      }
    }

    // Question 7: Quand triste, besoin
    if (lowerQuestion.contains('triste') || lowerQuestion.contains('besoin')) {
      if (lowerAnswer.contains('parler') || lowerAnswer.contains('écout')) {
        return "a besoin de${isFemale ? '' : ''} parler et d'être écouté${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('seul')) {
        return "préfère${isFemale ? '' : ''} être seul${isFemale ? 'e' : ''} quand $subjectPronoun est triste";
      } else if (lowerAnswer.contains('câlin')) {
        return "a besoin de${isFemale ? '' : ''} câlins et de tendresse";
      } else if (lowerAnswer.contains('distraction')) {
        return "a besoin d'être${isFemale ? '' : ''} distrait${isFemale ? 'e' : ''}";
      }
    }

    // Question 8: Pardonne facilement
    if (lowerQuestion.contains('pardonn')) {
      if (lowerAnswer.contains('oui') || lowerAnswer.contains('facile')) {
        return "pardonne${isFemale ? '' : ''} facilement";
      } else if (lowerAnswer.contains('non') ||
          lowerAnswer.contains('jamais')) {
        return "a du mal à${isFemale ? '' : ''} pardonner";
      } else if (lowerAnswer.contains('dépend')) {
        return "pardonne${isFemale ? '' : ''} selon les circonstances";
      } else {
        return "pardonne${isFemale ? '' : ''} rarement";
      }
    }

    // Section 2: Vision du couple & mariage

    // Question 9: Mariage représente
    if (lowerQuestion.contains('mariage') &&
        lowerQuestion.contains('représente')) {
      if (lowerAnswer.contains('spirituel')) {
        return "voit${isFemale ? '' : ''} le mariage comme un engagement spirituel";
      } else if (lowerAnswer.contains('sécurité')) {
        return "considère${isFemale ? '' : ''} le mariage comme une sécurité";
      } else if (lowerAnswer.contains('complicité')) {
        return "associes${isFemale ? '' : ''} le mariage à la complicité";
      } else if (lowerAnswer.contains('stabilité')) {
        return "cherche${isFemale ? '' : ''} dans le mariage la stabilité sociale";
      }
    }

    // Question 10: Veut se marier
    if (lowerQuestion.contains('mari') &&
        (lowerQuestion.contains('quand') ||
            lowerQuestion.contains('bientôt'))) {
      if (lowerAnswer.contains('bientôt')) {
        return "veut${isFemale ? '' : ''} se marier bientôt";
      } else if (lowerAnswer.contains('quelques années')) {
        return "envisage${isFemale ? '' : ''} le mariage dans quelques années";
      } else if (lowerAnswer.contains('pas sûr')) {
        return "n'est${isFemale ? '' : ''} pas${isFemale ? '' : ''} sûr${isFemale ? 'e' : ''} du mariage";
      } else {
        return "ne${isFemale ? '' : ''} veut${isFemale ? '' : ''} pas${isFemale ? '' : ''} entendre parler de mariage";
      }
    }

    // Question 11: Plus important dans un couple
    if (lowerQuestion.contains('important') &&
        lowerQuestion.contains('couple')) {
      if (lowerAnswer.contains('communication')) {
        return "considère${isFemale ? '' : ''} la communication comme essentielle";
      } else if (lowerAnswer.contains('fidélité') ||
          lowerAnswer.contains('fidele')) {
        return "met${isFemale ? '' : ''} la fidélité au premier plan";
      } else if (lowerAnswer.contains('respect')) {
        return "accorde${isFemale ? '' : ''} une grande importance au respect";
      } else if (lowerAnswer.contains('amour')) {
        return "croit${isFemale ? '' : ''} que l'amour est la chose la plus importante";
      }
    }

    // Question 12: Régler les conflits
    if (lowerQuestion.contains('conflit') || lowerQuestion.contains('discut')) {
      if (lowerAnswer.contains('immédiatement') ||
          lowerAnswer.contains('immédiat')) {
        return "règle${isFemale ? '' : ''} les conflits immédiatement";
      } else if (lowerAnswer.contains('réflexion') ||
          lowerAnswer.contains('après')) {
        return "prend${isFemale ? '' : ''} le temps de réfléchir avant de régler les problèmes";
      } else if (lowerAnswer.contains('lendemain')) {
        return "préfère${isFemale ? '' : ''} attendre le lendemain pour parler";
      } else if (lowerAnswer.contains('prêt')) {
        return "attends${isFemale ? '' : ''} que l'autre soit prêt${isFemale ? 'e' : ''} pour discuter";
      }
    }

    // Question 13: Combien d'enfants
    if (lowerQuestion.contains('enfant')) {
      if (lowerAnswer == '1') {
        return "souhaite${isFemale ? '' : ''} un seul enfant";
      } else if (lowerAnswer == '2') {
        return "rêve${isFemale ? '' : ''} d'avoir deux enfants";
      } else if (lowerAnswer.contains('3') || lowerAnswer.contains('plus')) {
        return "veut${isFemale ? '' : ''} une grande famille";
      } else {
        return "n'est${isFemale ? '' : ''} pas${isFemale ? '' : ''} certain${isFemale ? 'e' : ''} concernant les enfants";
      }
    }

    // Question 14: Compte bancaire
    if (lowerQuestion.contains('compte') &&
        (lowerQuestion.contains('bancaire') ||
            lowerQuestion.contains('banque'))) {
      if (lowerAnswer.contains('commun')) {
        return "préfer${isFemale ? 'e' : ''} avoir un compte commun";
      } else if (lowerAnswer.contains('séparé')) {
        return "souhaite${isFemale ? '' : ''} garder ses comptes séparés";
      } else if (lowerAnswer.contains('mix')) {
        return "aim${isFemale ? 'e' : ''} avoir un mix des deux";
      } else {
        return "veut${isFemale ? '' : ''} en${isFemale ? '' : ''} discuter";
      }
    }

    // Question 15: Fidélité
    if (lowerQuestion.contains('fidélité') ||
        lowerQuestion.contains('fidele')) {
      if (lowerAnswer.contains('non négociable') ||
          lowerAnswer.contains('non-négociable')) {
        return "considère${isFemale ? '' : ''} la fidélité comme non négociable";
      } else if (lowerAnswer.contains('relative')) {
        return "a une vision${isFemale ? '' : ''} plus${isFemale ? '' : ''} nuancée de la fidélité";
      } else if (lowerAnswer.contains('circonstance')) {
        return "pense${isFemale ? '' : ''} que la fidélité dépend${isFemale ? '' : ''} des circonstances";
      } else {
        return "voit${isFemale ? '' : ''} la fidélité de manière${isFemale ? '' : ''} symbolique";
      }
    }

    // Section 3: Argent & Ambitions

    // Question 16: Objectif financier
    if (lowerQuestion.contains('objectif') &&
        (lowerQuestion.contains('financier') ||
            lowerQuestion.contains('argent'))) {
      if (lowerAnswer.contains('riche') || lowerAnswer.contains('richesse')) {
        return "aspire${isFemale ? '' : ''} à être${isFemale ? '' : ''} riche";
      } else if (lowerAnswer.contains('stable') ||
          lowerAnswer.contains('stabilité')) {
        return "cherche${isFemale ? '' : ''} la stabilité financière";
      } else if (lowerAnswer.contains('investir') ||
          lowerAnswer.contains('investissement')) {
        return "s'int${isFemale ? 'éresse' : 'éresse'} aux investissements";
      } else if (lowerAnswer.contains('voyage')) {
        return "rêve${isFemale ? '' : ''} de voyager grâce à ses finances";
      }
    }

    // Question 17: Économe/Dépensier
    if (lowerQuestion.contains('économe') ||
        lowerQuestion.contains('dépensier') ||
        lowerAnswer.contains('depensier')) {
      if (lowerAnswer.contains('économe') || lowerAnswer.contains('econome')) {
        return "est${isFemale ? 'e' : ''} économe${isFemale ? '' : ''} et${isFemale ? '' : ''} prudent${isFemale ? 'e' : ''} avec l'argent";
      } else if (lowerAnswer.contains('dépensier') ||
          lowerAnswer.contains('depensier')) {
        return "a tendance à${isFemale ? '' : ''} dépenser${isFemale ? '' : ''} facilement";
      } else if (lowerAnswer.contains('équilibré') ||
          lowerAnswer.contains('equilibre')) {
        return "trouve${isFemale ? '' : ''} un équilibre entre économie et dépenses";
      } else {
        return "est${isFemale ? 'e' : ''} imprévisible${isFemale ? '' : ''} avec l'argent";
      }
    }

    // Question 18: Sécurité/Poit sentarse
    if (lowerQuestion.contains('sécurité') ||
        lowerQuestion.contains('emploi') ||
        lowerQuestion.contains('entrepreneur')) {
      if (lowerAnswer.contains('sécurité') || lowerAnswer.contains('emploi')) {
        return "cherche${isFemale ? '' : ''} la sécurité de l'emploi";
      } else if (lowerAnswer.contains('entrepreneur')) {
        return "a l'âme${isFemale ? '' : ''} d'un${isFemale ? 'e' : ''} entrepreneur${isFemale ? '' : ''}";
      } else if (lowerAnswer.contains('freelance')) {
        return "préfer${isFemale ? 'e' : ''} le travail en freelance";
      } else {
        return "n'a${isFemale ? '' : ''} pas${isFemale ? '' : ''} de préférence particulière";
      }
    }

    // Question 19: Argent dans le couple
    if (lowerQuestion.contains('argent') && lowerQuestion.contains('couple')) {
      if (lowerAnswer.contains('transparent')) {
        return "souhaite${isFemale ? '' : ''} une totale transparence sur l'argent";
      } else if (lowerAnswer.contains('privé')) {
        return "préfer${isFemale ? 'e' : ''} garder ses finances privées";
      } else if (lowerAnswer.contains('mixte')) {
        return "aim${isFemale ? 'e' : ''} un système mixte pour l'argent";
      } else {
        return "veut${isFemale ? '' : ''} rester flexible sur la question de l'argent";
      }
    }

    // Question 20: Rêve de vie
    if (lowerQuestion.contains('rêve') ||
        lowerQuestion.contains('reve') ||
        lowerQuestion.contains('vie')) {
      if (lowerAnswer.contains('maison') || lowerAnswer.contains('famille')) {
        return "rêve${isFemale ? '' : ''} d'une maison familiale";
      } else if (lowerAnswer.contains('carrière') ||
          lowerAnswer.contains('carriere')) {
        return "aspire${isFemale ? '' : ''} à une carrière internationale";
      } else if (lowerAnswer.contains('business') ||
          lowerAnswer.contains('entreprise')) {
        return "souhaite${isFemale ? '' : ''} avoir un business prospère";
      } else {
        return "aspire${isFemale ? '' : ''} à une vie simple et paisible";
      }
    }

    // Section 4: Habitudes & Goûts

    // Question 21: Plat préféré
    if (lowerQuestion.contains('plat') ||
        lowerQuestion.contains('nourriture') ||
        lowerQuestion.contains('cuisine')) {
      if (lowerAnswer.contains('local') ||
          lowerAnswer.contains('africain') ||
          lowerAnswer.contains('traditionnel')) {
        return "aime${isFemale ? '' : ''} la cuisine locale";
      } else if (lowerAnswer.contains('européen') ||
          lowerAnswer.contains('europeen')) {
        return "appréci${isFemale ? 'e' : ''} la cuisine européenne";
      } else if (lowerAnswer.contains('fast')) {
        return "ne${isFemale ? '' : ''} dit${isFemale ? '' : ''} pas non à un fast-food";
      } else {
        return "n'est${isFemale ? '' : ''} pas${isFemale ? '' : ''} difficile${isFemale ? 'e' : ''} sur la nourriture";
      }
    }

    // Question 22: Couleur préférée
    if (lowerQuestion.contains('couleur')) {
      if (lowerAnswer.contains('rouge')) {
        return "aime${isFemale ? '' : ''} le rouge, une couleur qui lui correspond";
      } else if (lowerAnswer.contains('bleu')) {
        return "aime${isFemale ? '' : ''} le bleu, une couleur apaisante";
      } else if (lowerAnswer.contains('noir')) {
        return "aime${isFemale ? '' : ''} le noir,${isFemale ? '' : ''} sobre et élégant${isFemale ? 'e' : ''}";
      } else {
        return "aime${isFemale ? '' : ''} le blanc, une couleur de pureté";
      }
    }

    // Question 23: Sorties/Rester à la maison
    if (lowerQuestion.contains('sortie') ||
        lowerQuestion.contains('maison') ||
        lowerQuestion.contains('rester')) {
      if (lowerAnswer.contains('sortie')) {
        return "adore${isFemale ? '' : ''} sortir${isFemale ? '' : ''} et${isFemale ? '' : ''} découvrir${isFemale ? '' : ''} de${isFemale ? '' : ''} nouveaux${isFemale ? '' : ''} endroits";
      } else if (lowerAnswer.contains('maison')) {
        return "préfer${isFemale ? 'e' : ''} rester${isFemale ? '' : ''} bien${isFemale ? '' : ''} au${isFemale ? '' : ''} chaud${isFemale ? '' : ''} à${isFemale ? '' : ''} la${isFemale ? '' : ''} maison";
      } else if (lowerAnswer.contains('voyage')) {
        return "adore${isFemale ? '' : ''} voyager${isFemale ? '' : ''} et${isFemale ? '' : ''} explorer${isFemale ? '' : ''} le${isFemale ? '' : ''} monde";
      } else {
        return "s'int${isFemale ? 'éresse' : 'éresse'} au sport";
      }
    }

    // Question 24: Moment préféré de la journée
    if (lowerQuestion.contains('moment') ||
        lowerQuestion.contains('préféré') ||
        lowerQuestion.contains('prefere')) {
      if (lowerAnswer.contains('matin')) {
        return "est${isFemale ? 'e' : ''} plus productive le matin";
      } else if (lowerAnswer.contains('après-midi')) {
        return "appréci${isFemale ? 'e' : ''} particulièrement l'après-midi";
      } else if (lowerAnswer.contains('soir')) {
        return "est${isFemale ? 'e' : ''} plus épanouie le soir";
      } else {
        return "aime${isFemale ? '' : ''} les nuits calmes";
      }
    }

    // Question 25: Romantique/Pragmatique
    if (lowerQuestion.contains('romantique') ||
        lowerQuestion.contains('pragmatique') ||
        lowerQuestion.contains('spontan')) {
      if (lowerAnswer.contains('romantique')) {
        return "est${isFemale ? 'e' : ''} plutôt romantique dans l'âme";
      } else if (lowerAnswer.contains('pragmatique')) {
        return "a une approche pragmatique de la vie";
      } else if (lowerAnswer.contains('spontan')) {
        return "est${isFemale ? 'e' : ''} spontané${isFemale ? 'e' : ''} et aime improviser";
      } else {
        return "est${isFemale ? 'e' : ''} réservé${isFemale ? 'e' : ''} dans sa façon d'être";
      }
    }

    // Question 26: Plus sensible à
    if (lowerQuestion.contains('sensible')) {
      if (lowerAnswer.contains('mot') || lowerAnswer.contains('parole')) {
        return "est${isFemale ? 'e' : ''} très${isFemale ? '' : ''} sensible${isFemale ? '' : ''} aux mots blessants";
      } else if (lowerAnswer.contains('indifférence')) {
        return "souffre${isFemale ? '' : ''} beaucoup${isFemale ? '' : ''} de l'indifférence";
      } else if (lowerAnswer.contains('mensonge')) {
        return "ne${isFemale ? '' : ''} support${isFemale ? 'e' : 'e'} pas le mensonge";
      } else if (lowerAnswer.contains('critique')) {
        return "est${isFemale ? 'e' : ''} sensible${isFemale ? '' : ''} aux critiques";
      }
    }

    // Question 27: Anniversaire important
    if (lowerQuestion.contains('anniversaire')) {
      if (lowerAnswer.contains('très') || lowerAnswer.contains('tres')) {
        return "accorde${isFemale ? '' : ''} une grande importance à son anniversaire";
      } else if (lowerAnswer.contains('moyenne')) {
        return "célèbre${isFemale ? '' : ''} son anniversaire de${isFemale ? '' : ''} manière${isFemale ? '' : ''} modérée";
      } else if (lowerAnswer.contains('peu')) {
        return "n'attache${isFemale ? '' : ''} pas${isFemale ? '' : ''} beaucoup${isFemale ? '' : ''} d'importance${isFemale ? '' : ''} aux${isFemale ? '' : ''} anniversaires";
      } else {
        return "ne${isFemale ? '' : ''} fête${isFemale ? '' : ''} généralement${isFemale ? '' : ''} pas${isFemale ? '' : ''} son anniversaire";
      }
    }

    // Question 28: Préfère recevoir
    if (lowerQuestion.contains('préfère') &&
        (lowerQuestion.contains('recevoir') ||
            lowerQuestion.contains('prefere'))) {
      if (lowerAnswer.contains('cadeau')) {
        return "appréci${isFemale ? 'e' : ''} recevoir${isFemale ? '' : ''} des${isFemale ? '' : ''} cadeaux";
      } else if (lowerAnswer.contains('temps')) {
        return "préfer${isFemale ? 'e' : ''} recevoir${isFemale ? '' : ''} du${isFemale ? '' : ''} temps${isFemale ? '' : ''} de${isFemale ? '' : ''} qualité";
      } else if (lowerAnswer.contains('attention')) {
        return "appréci${isFemale ? 'e' : ''} surtout les marques${isFemale ? '' : ''} d'attention";
      } else {
        return "a besoin${isFemale ? '' : ''} de${isFemale ? '' : ''} soutien${isFemale ? '' : ''} moral";
      }
    }

    // Section 5: Intimité & Proximité

    // Question 29: Démostratif(ve)
    if (lowerQuestion.contains('démonstratif') ||
        lowerQuestion.contains('demonstratif')) {
      if (lowerAnswer.contains('oui') && !lowerAnswer.contains('non')) {
        return "est${isFemale ? 'e' : ''} démonstratif${isFemale ? 've' : ''} et expresif${isFemale ? 've' : ''}";
      } else if (lowerAnswer.contains('non') && !lowerAnswer.contains('oui')) {
        return "n'est${isFemale ? '' : ''} pas${isFemale ? '' : ''} très démonstratif${isFemale ? 've' : ''}";
      } else if (lowerAnswer.contains('peu')) {
        return "est${isFemale ? 'e' : ''} peu démonstratif${isFemale ? 've' : ''}";
      } else {
        return "est${isFemale ? 'e' : ''} démonstratif${isFemale ? 've' : ''} uniquement en privé";
      }
    }

    // Question 30: Surprises
    if (lowerQuestion.contains('surprise')) {
      if (lowerAnswer.contains('ravit') || lowerAnswer.contains('adore')) {
        return "adore${isFemale ? '' : ''} les surprises";
      } else if (lowerAnswer.contains('stress')) {
        return "est${isFemale ? 'e' : ''} plutôt stressé${isFemale ? 'e' : ''} par les surprises";
      } else if (lowerAnswer.contains('indiffér')) {
        return "reste${isFemale ? '' : ''} indifférent${isFemale ? 'e' : ''} aux surprises";
      } else {
        return "réagit${isFemale ? '' : ''} différemment selon le contexte aux surprises";
      }
    }

    // Question 31: Jaloux(se)
    if (lowerQuestion.contains('jaloux') || lowerQuestion.contains('jalouse')) {
      if (lowerAnswer.contains('oui') && !lowerAnswer.contains('non')) {
        return "est${isFemale ? 'se' : 'oux'} dans l'âme";
      } else if (lowerAnswer.contains('non') && !lowerAnswer.contains('oui')) {
        return "fait${isFemale ? '' : ''} confiance et n'est pas jaloux${isFemale ? 'se' : ''}";
      } else if (lowerAnswer.contains('parfois')) {
        return "est${isFemale ? 'e' : ''} parfois${isFemale ? '' : ''} jaloux${isFemale ? 'se' : ''}";
      } else {
        return "est${isFemale ? 'e' : ''} très${isFemale ? '' : ''} jaloux${isFemale ? 'se' : ''}";
      }
    }

    // Question 32: Supporte mal
    if (lowerQuestion.contains('supporte') ||
        lowerQuestion.contains('tolère')) {
      if (lowerAnswer.contains('silence')) {
        return "ne${isFemale ? '' : ''} support${isFemale ? 'e' : 'e'} pas le silence";
      } else if (lowerAnswer.contains('attention')) {
        return "souffre${isFemale ? '' : ''} quand on${isFemale ? '' : ''} lui${isFemale ? '' : ''} manque d'attention";
      } else if (lowerAnswer.contains('absence')) {
        return "a du mal avec l'absence";
      } else if (lowerAnswer.contains('critique')) {
        return "support mal les critiques";
      }
    }

    // Question 33: Dire "Je t'aime"
    if (lowerQuestion.contains("je t'aime") ||
        lowerQuestion.contains('je t aime')) {
      if (lowerAnswer.contains('souvent')) {
        return "n'hésite${isFemale ? '' : ''} pas à dire \"je t'aime\" souvent";
      } else if (lowerAnswer.contains('rarement')) {
        return "préfer${isFemale ? 'e' : ''} limiter les \"je t'aime\"";
      } else if (lowerAnswer.contains('nécessaire') ||
          lowerAnswer.contains('necessaire')) {
        return "dit${isFemale ? '' : ''} \"je t'aime\" quand c'est nécessaire";
      } else {
        return "préfer${isFemale ? 'e' : ''} montrer son amour par des actes";
      }
    }

    // Section 6: Valeurs & Spiritualité

    // Question 34: Religion
    if (lowerQuestion.contains('religion') ||
        lowerQuestion.contains('spirituel')) {
      if (lowerAnswer.contains('centrale')) {
        return "a la foi au centre de sa vie";
      } else if (lowerAnswer.contains('importante')) {
        return "accorde${isFemale ? '' : ''} une grande importance à la religion";
      } else if (lowerAnswer.contains('secondaire')) {
        return "considère${isFemale ? '' : ''} la religion comme secondaire";
      } else {
        return "n'attache${isFemale ? '' : ''} pas beaucoup d'importance à la religion";
      }
    }

    // Question 35: Partenaire idéal
    if (lowerQuestion.contains('partenaire')) {
      if (lowerAnswer.contains('ambitieux') ||
          lowerAnswer.contains('ambitieuse')) {
        return "cherche${isFemale ? '' : ''} un${isFemale ? 'e' : ''} partenaire ambitieux${isFemale ? 'se' : ''}";
      } else if (lowerAnswer.contains('stable') ||
          lowerAnswer.contains('stabilité')) {
        return "souhaite${isFemale ? '' : ''} un${isFemale ? 'e' : ''} partenaire stable";
      } else if (lowerAnswer.contains('affectueux') ||
          lowerAnswer.contains('affectueuse')) {
        return "veut${isFemale ? '' : ''} un${isFemale ? 'e' : ''} partenaire affectueux${isFemale ? 'se' : ''}";
      } else {
        return "désire${isFemale ? '' : ''} un${isFemale ? 'e' : ''} partenaire spirituel${isFemale ? 'le' : 'l'}";
      }
    }

    // Question 36: Respect
    if (lowerQuestion.contains('respect')) {
      if (lowerAnswer.contains('fidélité') ||
          lowerAnswer.contains('fidélité')) {
        return "associes le respect à la fidélité";
      } else if (lowerAnswer.contains('politesse')) {
        return "considère${isFemale ? '' : ''} la politesse comme essentielle";
      } else if (lowerAnswer.contains('transparence')) {
        return "met${isFemale ? '' : ''} la transparence au coeur du respect";
      } else {
        return "associes le respect à la loyauté";
      }
    }

    // Question 37: Résoudre problèmes
    if (lowerQuestion.contains('problème') ||
        lowerQuestion.contains('résoudre')) {
      if (lowerAnswer.contains('privé') || lowerAnswer.contains('seul')) {
        return "préfer${isFemale ? 'e' : ''} résoudre les problèmes en privé";
      } else if (lowerAnswer.contains('conseil')) {
        return "sollicite des conseils extérieurs";
      } else if (lowerAnswer.contains('famille')) {
        return "implique souvent sa famille dans la résolution des problèmes";
      } else {
        return "préfer${isFemale ? 'e' : ''} régler les problèmes seul${isFemale ? 'e' : ''}";
      }
    }

    // Section 7: Communication

    // Question 38: Parle beaucoup
    if (lowerQuestion.contains('parle') || lowerQuestion.contains('beaucoup')) {
      if (lowerAnswer.contains('oui') && !lowerAnswer.contains('non')) {
        return "est${isFemale ? 'e' : ''} plutôt bavard${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('non') && !lowerAnswer.contains('oui')) {
        return "n'est${isFemale ? '' : ''} pas très causant${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('humeur')) {
        return "parle selon son humeur";
      } else {
        return "ne parle beaucoup que quand elle a confiance";
      }
    }

    // Question 39: Préféré: Appels/Messages/Face à face
    if (lowerQuestion.contains('appel') ||
        lowerQuestion.contains('message') ||
        lowerQuestion.contains('face')) {
      if (lowerAnswer.contains('appel')) {
        return "préfer${isFemale ? 'e' : ''} communiquer par appels";
      } else if (lowerAnswer.contains('message')) {
        return "aim${isFemale ? 'e' : ''} mieux les messages textes";
      } else if (lowerAnswer.contains('face')) {
        return "préfer${isFemale ? 'e' : ''} les discussions en face à face";
      } else {
        return "préfer${isFemale ? 'e' : ''} le silence aux conversations";
      }
    }

    // Question 40: Blessé(e), que fait-on
    if (lowerQuestion.contains('blessé') ||
        lowerQuestion.contains('blesse') ||
        lowerQuestion.contains('blessée')) {
      if (lowerAnswer.contains('dis')) {
        return "en parle directement quand elle est blessée";
      } else if (lowerAnswer.contains('ferme')) {
        return "se ferme quand elle est blessée";
      } else if (lowerAnswer.contains('boude')) {
        return "boude quand elle se sent blessée";
      } else {
        return "ignore la blessure pour ne pas envenimer les choses";
      }
    }

    // Section 8: Questions stratégiques

    // Question 41: Déteste le plus
    if (lowerQuestion.contains('déteste') ||
        lowerQuestion.contains('deteste')) {
      if (lowerAnswer.contains('mensonge') || lowerAnswer.contains('menteur')) {
        return "ne${isFemale ? '' : ''} support${isFemale ? 'e' : 'e'} pas le mensonge";
      } else if (lowerAnswer.contains('trahison')) {
        return "déteste par dessus tout la trahison";
      } else if (lowerAnswer.contains('ambition')) {
        return "ne${isFemale ? '' : ''} support${isFemale ? 'e' : 'e'} pas le manque d'ambition";
      } else {
        return "a horreur de l'indifférence";
      }
    }

    // Question 42: Plus grand rêve avec partenaire
    if (lowerQuestion.contains('rêve') &&
        (lowerQuestion.contains('partenaire') ||
            lowerQuestion.contains('conjoint'))) {
      if (lowerAnswer.contains('voyage')) {
        return "rêve de voyager à deux avec son partenaire";
      } else if (lowerAnswer.contains('famille') ||
          lowerAnswer.contains('enfant')) {
        return "souhaite fonder une famille avec son partenaire";
      } else if (lowerAnswer.contains('réussir')) {
        return "veut réussir ensemble avec son partenaire";
      } else {
        return "aspire à la paix et la stabilité avec son partenaire";
      }
    }

    // Question 43: Plus sensible à
    if (lowerQuestion.contains('sensible') ||
        lowerQuestion.contains('sensible')) {
      if (lowerAnswer.contains('ton')) {
        return "est${isFemale ? 'e' : ''} très${isFemale ? '' : ''} sensible${isFemale ? '' : ''} au ton utilisé${isFemale ? 'e' : ''}";
      } else if (lowerAnswer.contains('attitude')) {
        return "capte immédiatement les attitudes négatives";
      } else if (lowerAnswer.contains('geste')) {
        return "est${isFemale ? 'e' : ''} particulièrement attentive aux gestes";
      } else {
        return "souffre beaucoup de l'absence";
      }
    }

    // Question 44: Plus actif sur réseaux
    if (lowerQuestion.contains('whatsapp') ||
        lowerQuestion.contains('facebook') ||
        lowerQuestion.contains('instagram')) {
      if (lowerAnswer.contains('whatsapp')) {
        return "est${isFemale ? 'e' : ''} plus actif${isFemale ? 've' : ''} sur WhatsApp";
      } else if (lowerAnswer.contains('facebook')) {
        return "utilise surtout Facebook";
      } else if (lowerAnswer.contains('instagram')) {
        return "est${isFemale ? 'e' : ''} plus présente sur Instagram";
      } else {
        return "n'est${isFemale ? '' : ''} pas très actif${isFemale ? 've' : ''} sur les réseaux sociaux";
      }
    }

    // Question 45: Préféré vivre
    if (lowerQuestion.contains('vivre') || lowerQuestion.contains('habiter')) {
      if (lowerAnswer.contains('ville')) {
        return "préfer${isFemale ? 'e' : ''} vivre en ville";
      } else if (lowerAnswer.contains('étranger') ||
          lowerAnswer.contains('etranger')) {
        return "aimerait vivre à l'étranger";
      } else if (lowerAnswer.contains('campagne')) {
        return "préfer${isFemale ? 'e' : ''} la tranquillité de la campagne";
      } else {
        return "n'a pas de préférence particulière pour le lieu de vie";
      }
    }

    // Question 46: Besoin d'espace personnel
    if (lowerQuestion.contains('espace') ||
        lowerQuestion.contains('personnel')) {
      if (lowerAnswer.contains('oui') && !lowerAnswer.contains('non')) {
        return "a besoin d'avoir son espace personnel";
      } else if (lowerAnswer.contains('non') && !lowerAnswer.contains('oui')) {
        return "n'a pas besoin d'espace personnel";
      } else if (lowerAnswer.contains('parfois')) {
        return "a parfois besoin de son espace";
      } else {
        return "a rarement besoin d'être seul${isFemale ? 'e' : ''}";
      }
    }

    // Question 47: Plus rationnel/émotionnel/spirituel
    if (lowerQuestion.contains('rationnel') ||
        lowerQuestion.contains('émotionnel') ||
        lowerQuestion.contains('emotionnel') ||
        lowerQuestion.contains('spirituel')) {
      if (lowerAnswer.contains('rationnel')) {
        return "a une approche plutôt rationnelle de la vie";
      } else if (lowerAnswer.contains('émotionnel') ||
          lowerAnswer.contains('emotionnel')) {
        return "est plutôt${isFemale ? 't' : ''} émotionnel${isFemale ? 'le' : 'l'}";
      } else if (lowerAnswer.contains('spirituel')) {
        return "a une approche spirituelle de la vie";
      } else {
        return "procède de manière logique dans ses décisions";
      }
    }

    // Question 48: Planifier/Improviser
    if (lowerQuestion.contains('planifier') ||
        lowerQuestion.contains('improviser') ||
        lowerQuestion.contains('improvis')) {
      if (lowerAnswer.contains('planifier') ||
          lowerAnswer.contains('planification')) {
        return "aim${isFemale ? 'e' : ''} bien planifier les choses à l'avance";
      } else if (lowerAnswer.contains('improviser') ||
          lowerAnswer.contains('improvis')) {
        return "a tendance à improviser";
      } else if (lowerAnswer.contains('équilibrer') ||
          lowerAnswer.contains('equilibrer')) {
        return "trouve un équilibre entre planification et improvisation";
      } else {
        return "préfer${isFemale ? 'e' : ''} suivre le courant sans trop réfléchir";
      }
    }

    // Question 49: Se sent aimé(e) quand
    if (lowerQuestion.contains('aimé') &&
        (lowerQuestion.contains('quand') || lowerQuestion.contains('sent'))) {
      if (lowerAnswer.contains('écoute')) {
        return "se sent aimée quand on l'écoute vraiment";
      } else if (lowerAnswer.contains('surprend')) {
        return "a besoin de surprises pour se sentir aimée";
      } else if (lowerAnswer.contains('soutien')) {
        return "se sent aimée quand on la soutient";
      } else {
        return "a besoin d'être rassurée pour se sentir aimée";
      }
    }

    // Question 50: Crise relationnelle
    if (lowerQuestion.contains('crise') || lowerQuestion.contains('travers')) {
      if (lowerAnswer.contains('bats') || lowerAnswer.contains('battre')) {
        return "se bat toujours pour sa relation";
      } else if (lowerAnswer.contains('réfléchis') ||
          lowerAnswer.contains('reflechis')) {
        return "prend le temps de réfléchir en cas de crise";
      } else if (lowerAnswer.contains('recule') ||
          lowerAnswer.contains('recul')) {
        return "prend du recul quand la relation traverse une crise";
      } else {
        return "n'hésite pas à demander de l'aide extérieure en cas de crise";
      }
    }

    // Reformulation générique avec variations
    final genericPatterns = [
      "a comme caractéristique: $cleanAnswer",
      "se définit par: $cleanAnswer",
      "montre à travers: $cleanAnswer",
      "est caractérisé${isFemale ? 'e' : ''} par: $cleanAnswer",
      "exprime à travers: $cleanAnswer",
      "fait partie de ses valeurs: $cleanAnswer",
      "rejoint ses convictions: $cleanAnswer",
      "fait partie de sa personnalité: $cleanAnswer",
    ];

    return genericPatterns[index % genericPatterns.length];
  }
}
