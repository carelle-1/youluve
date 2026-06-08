import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/endpoints.dart';
import '../firebase_options.dart';
import '../models/questionnaire.dart';
import '../models/social.dart';
import '../utils/encoding_helper.dart';
import 'auth_service.dart';
import 'firestore_social_service.dart';
import 'gemini_service.dart';
import 'theme_service.dart';

class UserService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _usersCol =>
      _db.collection('users');

  static int _uidToStableInt(String uid) {
    var hash = 0;
    for (final c in uid.codeUnits) {
      hash = ((hash * 31) + c) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static Future<QueryDocumentSnapshot<Map<String, dynamic>>?> _findUserById(
    int id,
  ) async {
    final q = await _usersCol.where('id', isEqualTo: id).limit(1).get();
    if (q.docs.isNotEmpty) return q.docs.first;
    return null;
  }

  static Map<String, dynamic> _adminUserPayloadToProfile(
    Map<String, dynamic> payload,
    String uid,
  ) {
    final firstName = (payload['first_name'] ?? '').toString().trim();
    final username = (payload['username'] ?? firstName).toString().trim();
    return {
      'id': payload['id'] ?? _uidToStableInt(uid),
      'uid': uid,
      'email': (payload['email'] ?? '').toString().trim(),
      'first_name': firstName,
      'last_name': (payload['last_name'] ?? '').toString().trim(),
      'phone': (payload['phone'] ?? '').toString().trim(),
      'birth_date': (payload['birth_date'] ?? '').toString().trim(),
      'gender': (payload['gender'] ?? '').toString().trim(),
      'username': username,
      'username_lower': username.toLowerCase(),
      'first_name_lower': firstName.toLowerCase(),
      'role': (payload['role'] ?? 'user').toString().trim().toLowerCase(),
      'is_active': payload['is_active'] != false,
      'updated_at': FieldValue.serverTimestamp(),
    };
  }

  static Future<Map<String, String>> _headers() async {
    final token = await ApiService.getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Aucun token d acces');
    }
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  static Future<List<UserSummary>> getUsers() =>
      FirestoreSocialService.getUsers();

  static Future<void> deleteUserAccount() async {
    final headers = await _headers();
    final response = await http.delete(
      Uri.parse(Endpoints.userDelete),
      headers: headers,
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      throw Exception('Erreur lors de la suppression du compte');
    }
  }

  static Future<List<Map<String, dynamic>>> getUsersFromApi() async {
    final headers = await _headers();
    final response = await http.get(
      Uri.parse(Endpoints.users),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      List<Map<String, dynamic>> result;
      if (decoded is List) {
        result = decoded.cast<Map<String, dynamic>>();
      } else if (decoded is Map && decoded['results'] is List) {
        result = (decoded['results'] as List).cast<Map<String, dynamic>>();
      } else {
        return [];
      }
      // Appliquer la correction d'encodage sur toutes les données
      return result.map((user) => EncodingHelper.fixMapEncoding(user)).toList();
    }
    throw Exception('Erreur lors du chargement des utilisateurs');
  }

  static Future<Map<String, dynamic>> getInvitations() =>
      FirestoreSocialService.getInvitations();
  static Future<void> sendInvitation(int toUserId) =>
      FirestoreSocialService.sendInvitation(toUserId);
  static Future<Map<String, dynamic>> respondInvitation(
    int invitationId,
    String action,
  ) => FirestoreSocialService.respondInvitation(invitationId, action);
  static Future<Questionnaire> getMatchQuestionnaire(int matchId) =>
      FirestoreSocialService.getMatchQuestionnaire(matchId);
  static Future<Map<String, dynamic>> submitMatchAnswers({
    required int matchId,
    required String questionnaireId,
    required List<Map<String, dynamic>> answers,
  }) => FirestoreSocialService.submitMatchAnswers(
    matchId: matchId,
    questionnaireId: questionnaireId,
    answers: answers,
  );
  static Future<void> scheduleMatch({
    required int matchId,
    required DateTime scheduledAt,
  }) => FirestoreSocialService.scheduleMatch(
    matchId: matchId,
    scheduledAt: scheduledAt,
  );
  static Future<List<AppNotification>> getNotifications() =>
      FirestoreSocialService.getNotifications();
  static Future<void> notificationRead(int notificationId) =>
      FirestoreSocialService.notificationRead(notificationId);
  static Future<void> markMatchResultSeen(int matchId) =>
      FirestoreSocialService.markMatchResultSeen(matchId);
  static Future<List<MatchScore>> getMatches() =>
      FirestoreSocialService.getMatches();
  static Future<List<Friend>> getFriends() =>
      FirestoreSocialService.getFriends();
  static Future<Conversation> createConversation(int partnerId) =>
      FirestoreSocialService.createConversation(partnerId);
  static Future<int?> findConversationIdWithPartner(int partnerId) =>
      FirestoreSocialService.findConversationIdWithPartner(partnerId);
  static Future<List<ChatMessage>> getMessages(int conversationId) =>
      FirestoreSocialService.getMessages(conversationId);
  static Future<void> clearConversation(int conversationId) =>
      FirestoreSocialService.clearConversation(conversationId);
  static Future<void> markConversationRead(
    int conversationId, {
    int? lastMessageId,
  }) => FirestoreSocialService.markConversationRead(
    conversationId: conversationId,
    lastMessageId: lastMessageId,
  );
  static Stream<int> watchUnreadMessagesCount() =>
      FirestoreSocialService.watchUnreadMessagesCount();
  static Stream<Map<int, int>> watchUnreadMessagesByPartner() =>
      FirestoreSocialService.watchUnreadMessagesByPartner();

  // Stream pour écouter les nouveaux messages en temps réel
  static Stream<List<Map<String, dynamic>>> watchNewMessages() =>
      FirestoreSocialService.watchNewMessages();

  static Stream<int> watchUnreadMessagesCountFromApi({
    Duration interval = const Duration(seconds: 5),
  }) async* {
    while (true) {
      try {
        final total = await getUnreadMessagesCountFromApi();
        yield total;
      } catch (_) {
        // ignore
      }
      await Future.delayed(interval);
    }
  }

  static Stream<Map<int, int>> watchUnreadMessagesByPartnerFromApi({
    Duration interval = const Duration(seconds: 5),
  }) async* {
    while (true) {
      try {
        final data = await getUnreadMessagesByPartnerFromApi();
        yield data;
      } catch (_) {
        // ignore
      }
      await Future.delayed(interval);
    }
  }

  static Future<Map<String, int>> deleteChatMessages({
    required int conversationId,
    required List<int> messageIds,
  }) => FirestoreSocialService.deleteChatMessages(
    conversationId: conversationId,
    messageIds: messageIds,
  );
  static Future<ChatMessage> sendChatMedia({
    required int conversationId,
    String? text,
    String? mediaPath,
    String mediaType = 'text',
  }) => FirestoreSocialService.sendChatMedia(
    conversationId: conversationId,
    text: text,
    mediaPath: mediaPath,
    mediaType: mediaType,
  );

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is String) {
      try {
        return DateTime.parse(value);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<void> markConversationReadLocal(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      'chat_last_read_$conversationId',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  static Future<int> _getLastReadMillis(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('chat_last_read_$conversationId') ?? 0;
  }

  static bool _unreadDebugLogged = false;
  static bool _unreadApiErrorLogged = false;

  static int _extractUnreadCount(Map<String, dynamic> convo, int? meId) {
    const keys = [
      'unread_count',
      'unread',
      'unread_messages',
      'unread_messages_count',
      'unread_count_for_user',
      'unread_for_user',
    ];
    for (final key in keys) {
      if (convo.containsKey(key)) {
        final count = _asInt(convo[key]);
        if (count > 0) return count;
      }
    }
    // Try unread map keyed by user id or uid
    const mapKeys = [
      'unread_count_by_user',
      'unread_count_by_user_id',
      'unread_by_user',
      'unread_by',
      'unread_counts',
      'unread_count_by',
    ];
    for (final key in mapKeys) {
      final raw = convo[key];
      if (raw is Map) {
        if (meId != null && meId > 0) {
          final byId = _asInt(raw[meId.toString()] ?? raw[meId]);
          if (byId > 0) return byId;
        }
        // fallback: if map has single value
        final vals = raw.values.map(_asInt).where((v) => v > 0).toList();
        if (vals.isNotEmpty) return vals.first;
      }
    }
    return 0;
  }

  static int _extractPartnerId(Map<String, dynamic> convo, int? meId) {
    final partner = convo['partner'];
    if (partner is Map) {
      final id = _asInt(partner['id'] ?? partner['user_id']);
      if (id > 0) return id;
    }
    final pid = _asInt(convo['partner_id'] ?? convo['user_id']);
    if (pid > 0) return pid;
    final toUser = convo['to_user'];
    if (toUser is Map) {
      final id = _asInt(toUser['id'] ?? toUser['user_id']);
      if (id > 0) return id;
    }
    final fromUser = convo['from_user'];
    if (fromUser is Map) {
      final id = _asInt(fromUser['id'] ?? fromUser['user_id']);
      if (id > 0) return id;
    }
    final idsRaw = convo['participant_ids'] ?? convo['participants_ids'];
    if (idsRaw is List) {
      final ids = idsRaw.map((e) => _asInt(e)).where((e) => e > 0).toList();
      if (meId != null && meId > 0) {
        final other = ids.firstWhere((id) => id != meId, orElse: () => 0);
        if (other > 0) return other;
      }
      if (ids.isNotEmpty) return ids.first;
    }
    final participants = convo['participants'];
    if (participants is List) {
      final ids = participants
          .map((e) => e is Map ? _asInt(e['id']) : _asInt(e))
          .where((e) => e > 0)
          .toList();
      if (meId != null && meId > 0) {
        final other = ids.firstWhere((id) => id != meId, orElse: () => 0);
        if (other > 0) return other;
      }
      if (ids.isNotEmpty) return ids.first;
    }
    return 0;
  }

  static int _extractConversationId(Map<String, dynamic> convo) {
    final id = _asInt(convo['id'] ?? convo['conversation_id']);
    if (id > 0) return id;
    final convoObj = convo['conversation'];
    if (convoObj is Map) {
      final inner = _asInt(convoObj['id'] ?? convoObj['conversation_id']);
      if (inner > 0) return inner;
    }
    return 0;
  }

  static List<Map<String, dynamic>> _extractMessagesList(dynamic decoded) {
    if (decoded is List) {
      return decoded.cast<Map<String, dynamic>>();
    }
    if (decoded is Map<String, dynamic>) {
      final results = decoded['results'] ?? decoded['data'] ?? decoded['items'];
      if (results is List) {
        return results.cast<Map<String, dynamic>>();
      }
    }
    return <Map<String, dynamic>>[];
  }

  static Future<List<Map<String, dynamic>>> getChatMessagesRaw(
    int conversationId,
  ) async {
    final headers = await _headers();
    final response = await http.get(
      Uri.parse(Endpoints.chatMessages(conversationId)),
      headers: headers,
    );
    if (response.statusCode != 200) {
      throw Exception('Erreur chargement messages');
    }
    final decoded = jsonDecode(response.body);
    final messages = _extractMessagesList(decoded);
    // Appliquer la correction d'encodage sur les messages
    return messages.map((msg) => EncodingHelper.fixMapEncoding(msg)).toList();
  }

  static int _extractMessageSenderId(Map<String, dynamic> message) {
    return _asInt(
      message['sender_id'] ??
          message['sender']?['id'] ??
          message['from_user']?['id'],
    );
  }

  static DateTime? _extractMessageCreatedAt(Map<String, dynamic> message) {
    return _parseDate(
      message['created_at'] ?? message['createdAt'] ?? message['timestamp'],
    );
  }

  static Future<int> _countUnreadForConversation({
    required int conversationId,
    required int meId,
  }) async {
    final lastReadMillis = await _getLastReadMillis(conversationId);
    final lastRead = DateTime.fromMillisecondsSinceEpoch(lastReadMillis);
    final messages = await getChatMessagesRaw(conversationId);
    var count = 0;
    for (final m in messages) {
      final senderId = _extractMessageSenderId(m);
      if (senderId == 0 || senderId == meId) continue;
      final createdAt = _extractMessageCreatedAt(m);
      if (createdAt == null) continue;
      if (createdAt.isAfter(lastRead)) {
        count++;
      }
    }
    return count;
  }

  static Future<dynamic> _getChatConversationsDecoded() async {
    final headers = await _headers();
    final response = await http.get(
      Uri.parse(Endpoints.chatConversations),
      headers: headers,
    );
    if (response.statusCode != 200) {
      throw Exception('Erreur chargement conversations');
    }
    return jsonDecode(response.body);
  }

  static List<Map<String, dynamic>> _extractConversationsList(dynamic decoded) {
    if (decoded is List) {
      return decoded.cast<Map<String, dynamic>>();
    }
    if (decoded is Map<String, dynamic>) {
      final results = decoded['results'] ?? decoded['data'] ?? decoded['items'];
      if (results is List) {
        return results.cast<Map<String, dynamic>>();
      }
    }
    return <Map<String, dynamic>>[];
  }

  static int _extractTotalUnreadFromResponse(dynamic decoded, int? meId) {
    if (decoded is Map<String, dynamic>) {
      const keys = [
        'unread_total',
        'unread_count',
        'unread_messages_total',
        'unread_messages_count',
        'total_unread',
        'total_unread_messages',
        'unread_for_user',
        'unread_count_for_user',
        'unread_count_user',
        'unreadCount',
      ];
      for (final key in keys) {
        if (decoded.containsKey(key)) {
          final count = _asInt(decoded[key]);
          if (count > 0) return count;
        }
      }
      final meta =
          decoded['meta'] ?? decoded['pagination'] ?? decoded['summary'];
      if (meta is Map) {
        for (final key in keys) {
          if (meta.containsKey(key)) {
            final count = _asInt(meta[key]);
            if (count > 0) return count;
          }
        }
        // Sometimes nested unread_by_user map in meta
        final count = _extractUnreadCount(meta.cast<String, dynamic>(), meId);
        if (count > 0) return count;
      }
    }
    return 0;
  }

  static Future<List<Map<String, dynamic>>> getChatConversationsRaw() async {
    final decoded = await _getChatConversationsDecoded();
    final conversations = _extractConversationsList(decoded);
    // Appliquer la correction d'encodage sur les conversations
    return conversations
        .map((convo) => EncodingHelper.fixMapEncoding(convo))
        .toList();
  }

  static Future<int> getUnreadMessagesCountFromApi() async {
    final meId = await ApiService.getUserId();
    final decoded = await _getChatConversationsDecoded();
    final totalFromMeta = _extractTotalUnreadFromResponse(decoded, meId);
    if (totalFromMeta > 0) return totalFromMeta;
    final list = _extractConversationsList(decoded);
    var total = 0;
    final me = meId ?? 0;
    for (final convo in list) {
      final fromConvo = _extractUnreadCount(convo, meId);
      if (fromConvo > 0) {
        total += fromConvo;
        continue;
      }
      final conversationId = _extractConversationId(convo);
      if (conversationId > 0 && me > 0) {
        total += await _countUnreadForConversation(
          conversationId: conversationId,
          meId: me,
        );
      }
    }
    if (!_unreadDebugLogged) {
      _unreadDebugLogged = true;
      // ignore: avoid_print
      print(
        'Unread debug: list=${list.length} total=$total sampleKeys=${list.isNotEmpty ? list.first.keys.toList() : <String>[]}',
      );
    }
    return total;
  }

  static Future<Map<int, int>> getUnreadMessagesByPartnerFromApi() async {
    final meId = await ApiService.getUserId();
    final decoded = await _getChatConversationsDecoded();
    final list = _extractConversationsList(decoded);
    final out = <int, int>{};
    final me = meId ?? 0;
    for (final convo in list) {
      var count = _extractUnreadCount(convo, meId);
      final partnerId = _extractPartnerId(convo, meId);
      final conversationId = _extractConversationId(convo);
      if (count <= 0 && conversationId > 0 && me > 0) {
        count = await _countUnreadForConversation(
          conversationId: conversationId,
          meId: me,
        );
      }
      if (count > 0 && partnerId > 0) {
        out[partnerId] = count;
      }
    }
    return out;
  }

  static Future<List<PostItem>> getPosts({int? userId}) =>
      FirestoreSocialService.getPosts(userId: userId);
  static Future<PostItem> createPost({
    required String filePath,
    required String mediaType,
    String caption = '',
  }) => FirestoreSocialService.createPost(
    filePath: filePath,
    mediaType: mediaType,
    caption: caption,
  );
  static Future<PostItem> updatePost({required int postId, String? caption}) =>
      FirestoreSocialService.updatePost(postId: postId, caption: caption);
  static Future<void> deletePost(int postId) =>
      FirestoreSocialService.deletePost(postId);
  static Future<bool> toggleLike(int postId) =>
      FirestoreSocialService.toggleLike(postId);
  static Future<List<PostComment>> getComments(int postId) =>
      FirestoreSocialService.getComments(postId);
  static Future<List<UserSummary>> getPostLikes(int postId) =>
      FirestoreSocialService.getPostLikes(postId);
  static Future<PostComment> addComment(int postId, String text) =>
      FirestoreSocialService.addComment(postId, text);
  static Future<void> updateComment({
    required int postId,
    required int commentId,
    required String text,
  }) => FirestoreSocialService.updateComment(
    postId: postId,
    commentId: commentId,
    text: text,
  );
  static Future<void> deleteComment({
    required int postId,
    required int commentId,
  }) => FirestoreSocialService.deleteComment(
    postId: postId,
    commentId: commentId,
  );

  static Future<Questionnaire> getProfileQuestionnaire() async {
    return FirestoreSocialService.getProfileQuestionnaire();
  }

  static Future<List<Map<String, dynamic>>> getProfileAnswers() async {
    return FirestoreSocialService.getProfileAnswers();
  }

  static Future<void> submitProfileAnswers(
    String questionnaireId,
    List<Map<String, dynamic>> answers,
  ) async {
    await FirestoreSocialService.submitProfileAnswers(questionnaireId, answers);

    // Après avoir soumis les réponses, générer et sauvegarder le texte de personnalité via Gemini
    // Cela permet aux autres utilisateurs de voir le profil de personnalité généré par IA
    await _generateAndSaveGeminiPersonalityText(questionnaireId, answers);
  }

  /// Génère le texte de personnalité avec Gemini et le sauvegarde dans le profil
  static Future<void> _generateAndSaveGeminiPersonalityText(
    String questionnaireId,
    List<Map<String, dynamic>> answers,
  ) async {
    try {
      // Récupérer le questionnaire pour avoir les questions et résoudre les textes des choix
      Questionnaire questionnaire;
      try {
        questionnaire = await getProfileQuestionnaire();
      } catch (_) {
        debugPrint('[UserService] Questionnaire non disponible pour Gemini');
        return;
      }

      // Récupérer le nom et le genre de l'utilisateur pour personnaliser le texte
      String? userName;
      String? userGender;
      try {
        final profile = await AuthService.getProfile();
        if (profile['success'] == true &&
            profile['data'] is Map<String, dynamic>) {
          final data = profile['data'] as Map<String, dynamic>;
          final firstName = (data['first_name'] ?? '').toString().trim();
          final lastName = (data['last_name'] ?? '').toString().trim();
          userName = '$firstName $lastName'.trim();

          // Récupérer le genre de l'utilisateur
          final gender = (data['gender'] ?? '').toString().trim().toLowerCase();
          if (gender == 'male' || gender == 'female') {
            userGender = gender;
          }
        }
      } catch (_) {
        debugPrint(
          '[UserService] Impossible de récupérer les informations utilisateur',
        );
      }

      debugPrint('[UserService] Genre utilisateur récupéré: $userGender');

      // Appeler Gemini pour générer le texte de personnalité
      final generatedText = await GeminiService.generatePersonalityText(
        questionnaire: questionnaire,
        answers: answers,
        userName: userName,
        gender: userGender,
      );

      if (generatedText != null && generatedText.isNotEmpty) {
        // Sauvegarder le texte généré par Gemini dans le profil
        await updateProfile({
          'personality_gemini': generatedText,
          'personality_text': generatedText,
          'interest': generatedText,
        });
        debugPrint(
          '[UserService] Texte de personnalité Gemini sauvegardé: $generatedText',
        );
      } else {
        // Fallback: utiliser la méthode simple si Gemini échoue
        debugPrint(
          '[UserService] Gemini n\'a pas pu générer le texte, utilisation du fallback',
        );
        final fallbackText = GeminiService.generateFallbackPersonalityText(
          questionnaire: questionnaire,
          answers: answers,
          userName: userName,
          gender: userGender,
        );
        await updateProfile({
          'personality_gemini': fallbackText,
          'personality_text': fallbackText,
          'interest': fallbackText,
        });
        debugPrint(
          '[UserService] Texte de personnalité fallback sauvegardé: $fallbackText',
        );
      }
    } catch (e) {
      debugPrint('[UserService] Erreur génération texte Gemini: $e');
      // Ne pas lancer d'exception - le profil a été sauvegardé sans le texte Gemini
    }
  }

  /// Récupère le texte de personnalité généré par Gemini
  static Future<String?> getGeminiPersonalityText() async {
    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        return data['personality_gemini']?.toString();
      }
    } catch (e) {
      debugPrint('[UserService] Erreur récupération texte Gemini: $e');
    }
    return null;
  }

  // Génère un texte de personnalité à partir des réponses du questionnaire
  static String _generatePersonalityText(List<Map<String, dynamic>> answers) {
    if (answers.isEmpty) return '';

    final parts = <String>[];
    for (final answer in answers) {
      // Priorité à answer_text qui contient le texte lisible (nom du choix ou réponse texte)
      // choice contient l'ID du choix mais n'est plus utilisé pour l'affichage
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choice = answer['choice']?.toString().trim() ?? '';

      // Utiliser answer_text en priorité car il contient le texte lisible
      String text = answerText.isNotEmpty ? answerText : choice;
      if (text.isNotEmpty) {
        parts.add(text);
      }
    }

    return parts.join('; ');
  }

  // Génère un texte de personnalité avec résolution des choix via le questionnaire
  // reformule les questions avant les réponses pour plus de lisibilité
  static String _generatePersonalityTextWithQuestionnaire(
    List<Map<String, dynamic>> answers,
    Questionnaire questionnaire,
  ) {
    if (answers.isEmpty) return '';

    // Créer une map des questions par ID pour résoudre les textes des choix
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
          // Chercher le choix correspondant
          for (final choice in question.choices ?? []) {
            if (choice.id == choiceId) {
              text = choice.text.trim();
              break;
            }
          }
        }
        // Si pas trouvé dans le questionnaire, utiliser l'ID du choix (fallback)
        if (text.isEmpty) {
          text = choiceId;
        }
      }

      if (text.isNotEmpty) {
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

  static Future<Map<String, dynamic>> getPersonalityTemplate() async {
    return FirestoreSocialService.getPersonalityTemplate();
  }

  // Récupérer le profil d'un autre utilisateur par son ID
  static Future<Map<String, dynamic>?> getUserProfile(int userId) async {
    try {
      final headers = await _headers();
      final response = await http.get(
        Uri.parse('${Endpoints.users}$userId/'),
        headers: headers,
      );
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
    } catch (e) {
      debugPrint('[UserService] getUserProfile error: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>> savePersonalityTemplate({
    required List<String> lines,
    String title = '',
  }) async {
    return FirestoreSocialService.savePersonalityTemplate(
      lines: lines,
      title: title,
    );
  }

  static Future<void> updateProfile(Map<String, dynamic> payload) async {
    final headers = await _headers();
    final body = jsonEncode(payload);
    debugPrint('[UserService] updateProfile request payload: $payload');

    bool apiSuccess = false;
    try {
      final response = await http.patch(
        Uri.parse(Endpoints.profile),
        headers: headers,
        body: body,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        apiSuccess = true;
        debugPrint(
          '[UserService] updateProfile API success status=${response.statusCode} body=${response.body}',
        );
      } else {
        debugPrint(
          '[UserService] updateProfile API failed status=${response.statusCode} body=${response.body}',
        );
      }
    } catch (e) {
      debugPrint('[UserService] updateProfile API exception: $e');
    }

    // Always update Firestore user profile fields as fallback/local source of truth.
    await FirestoreSocialService.updateProfileFields(payload);

    // Keep local cached API user data in sync.
    try {
      final existing = await ApiService.getUserData() ?? <String, dynamic>{};
      final newData = <String, dynamic>{...existing, ...payload};
      if (newData.containsKey('career') && newData.containsKey('religion')) {
        final career = newData['career']?.toString().trim();
        final religion = newData['religion']?.toString().trim();
        if (career?.isNotEmpty == true && religion?.isNotEmpty == true) {
          newData['interest'] = 'Carrière: $career; Religion: $religion';
        }
      }
      final cacheCareer = newData['career']?.toString().trim() ?? '';
      final cacheReligion = newData['religion']?.toString().trim() ?? '';
      final cacheVillage = newData['village']?.toString().trim() ?? '';
      final cacheEthnie = newData['ethnie']?.toString().trim() ?? '';
      final existingInterest =
          newData['interest']?.toString().trim() ??
          newData['interests']?.toString().trim() ??
          '';
      if (cacheCareer.isNotEmpty ||
          cacheReligion.isNotEmpty ||
          cacheVillage.isNotEmpty ||
          cacheEthnie.isNotEmpty) {
        final interestParts = <String>[];
        if (cacheCareer.isNotEmpty) {
          interestParts.add('Carrière: $cacheCareer');
        }
        if (cacheReligion.isNotEmpty) {
          interestParts.add('Religion: $cacheReligion');
        }
        if (cacheVillage.isNotEmpty) {
          interestParts.add('Village: $cacheVillage');
        }
        if (cacheEthnie.isNotEmpty &&
            cacheEthnie.toLowerCase() != cacheVillage.toLowerCase()) {
          interestParts.add('Ethnie: $cacheEthnie');
        }
        final combinedInterest = interestParts.join('; ');
        if (combinedInterest.isNotEmpty) {
          newData['interest'] = combinedInterest;
        } else if (existingInterest.isNotEmpty) {
          newData['interest'] = existingInterest;
        }
      }
      await ApiService.saveUserData(newData);
    } catch (e) {
      debugPrint('[UserService] updateProfile cache sync failed: $e');
    }

    if (payload.containsKey('gender')) {
      await ThemeService.setGender(payload['gender']?.toString());
    }

    // Ne plus lancer d'exception si l'API échoue - les données sont sauvegardées localement
    // L'appelant peut vérifier apiSuccess s'il a besoin de savoir si l'API a réussi
    debugPrint(
      '[UserService] updateProfile completed. API success: $apiSuccess, local data saved.',
    );
  }

  static Future<void> setProfileMode(String mode) async {
    await updateProfile({'profile_mode': mode});
  }

  static Future<List<Map<String, dynamic>>> getCustomQuestions() async {
    final headers = await _headers();
    final response = await http.get(
      Uri.parse(Endpoints.customQuestions),
      headers: headers,
    );
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List).cast<Map<String, dynamic>>();
    }
    throw Exception('Erreur lors du chargement des questions personnalisees');
  }

  static Future<Map<String, dynamic>> createCustomQuestion({
    required String questionText,
    required String answerText,
  }) async {
    final headers = await _headers();
    final response = await http.post(
      Uri.parse(Endpoints.customQuestions),
      headers: headers,
      body: jsonEncode({
        'question_text': questionText,
        'answer_text': answerText,
      }),
    );
    if (response.statusCode != 201) {
      throw Exception('Erreur lors de la creation de la question');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> updateCustomQuestion({
    required int id,
    required String questionText,
    required String answerText,
  }) async {
    final headers = await _headers();
    final response = await http.patch(
      Uri.parse(Endpoints.customQuestionDetail(id)),
      headers: headers,
      body: jsonEncode({
        'question_text': questionText,
        'answer_text': answerText,
      }),
    );
    if (response.statusCode != 200) {
      throw Exception('Erreur lors de la mise a jour');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<void> deleteCustomQuestion(int id) async {
    final headers = await _headers();
    final response = await http.delete(
      Uri.parse(Endpoints.customQuestionDetail(id)),
      headers: headers,
    );
    if (response.statusCode != 204) {
      throw Exception('Erreur lors de la suppression');
    }
  }

  static Future<Map<String, dynamic>> uploadProfileImage(
    String filePath,
  ) async {
    final updated = await FirestoreSocialService.uploadProfileImage(filePath);
    final cached = await ApiService.getUserData() ?? <String, dynamic>{};
    final merged = <String, dynamic>{...cached, ...updated};
    await ApiService.saveUserData(merged);
    return merged;
  }

  static Future<Map<String, dynamic>> uploadCoverImage(String filePath) async {
    final updated = await FirestoreSocialService.uploadCoverImage(filePath);
    final cached = await ApiService.getUserData() ?? <String, dynamic>{};
    final merged = <String, dynamic>{...cached, ...updated};
    await ApiService.saveUserData(merged);
    return merged;
  }

  static Future<List<AdminUser>> getAdminUsers() async {
    try {
      final headers = await _headers();
      final response = await http.get(
        Uri.parse(Endpoints.adminUsers),
        headers: headers,
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as List;
        return data.map((e) => AdminUser.fromJson(e)).toList();
      }
    } catch (_) {}

    final q = await _usersCol.get();
    final users = q.docs
        .where((d) => d.data()['is_active'] != false)
        .map((d) => AdminUser.fromJson(d.data()))
        .toList();
    users.sort(
      (a, b) => ('${a.firstName} ${a.lastName}').toLowerCase().compareTo(
        '${b.firstName} ${b.lastName}'.toLowerCase(),
      ),
    );
    return users;
  }

  static Future<void> createAdminUser(Map<String, dynamic> payload) async {
    try {
      final headers = await _headers();
      final response = await http.post(
        Uri.parse(Endpoints.adminUsers),
        headers: headers,
        body: jsonEncode(payload),
      );
      if (response.statusCode == 201) return;
    } catch (_) {}

    final email = (payload['email'] ?? '').toString().trim();
    final password = (payload['password'] ?? '').toString();
    if (email.isEmpty || password.length < 6) {
      throw Exception('Email ou mot de passe invalide (minimum 6 caractères).');
    }

    final appName =
        'admin_create_${DateTime.now().microsecondsSinceEpoch.toString()}';
    FirebaseApp? secondaryApp;
    try {
      secondaryApp = await Firebase.initializeApp(
        name: appName,
        options: DefaultFirebaseOptions.currentPlatform,
      );
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final uid = cred.user?.uid;
      if (uid == null) {
        throw Exception('Impossible de créer le compte utilisateur.');
      }
      final profile = _adminUserPayloadToProfile(payload, uid);
      await _usersCol.doc(uid).set({
        ...profile,
        'created_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await secondaryAuth.signOut();
    } finally {
      if (secondaryApp != null) {
        await secondaryApp.delete();
      }
    }
  }

  static Future<void> updateAdminUser(
    int id,
    Map<String, dynamic> payload,
  ) async {
    try {
      final headers = await _headers();
      final response = await http.patch(
        Uri.parse(Endpoints.adminUserDetail(id)),
        headers: headers,
        body: jsonEncode(payload),
      );
      if (response.statusCode == 200) return;
    } catch (_) {}

    final found = await _findUserById(id);
    if (found == null) {
      throw Exception('Utilisateur introuvable');
    }
    final profile = _adminUserPayloadToProfile(payload, found.id);
    profile.remove('id');
    profile.remove('uid');
    profile.remove('email');
    profile.remove('created_at');
    profile.remove('password');
    await found.reference.set(profile, SetOptions(merge: true));
  }

  static Future<void> deleteAdminUser(int id) async {
    try {
      final headers = await _headers();
      final response = await http.delete(
        Uri.parse(Endpoints.adminUserDetail(id)),
        headers: headers,
      );
      if (response.statusCode == 204) return;
    } catch (_) {}

    final found = await _findUserById(id);
    if (found == null) return;
    await found.reference.set({
      'is_active': false,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Profile verification (Cloudinary upload via FirestoreSocialService)
  static Future<Map<String, dynamic>> verifyProfile({
    required String selfiePath,
    required String livenessPath,
    required List<String> actions,
  }) async {
    return FirestoreSocialService.verifyProfileWithMedia(
      selfiePath: selfiePath,
      livenessPath: livenessPath,
      actions: actions,
    );
  }

  // Upload de la pièce d'identité (recto et verso)
  static Future<Map<String, dynamic>> uploadIdCard({
    required String frontPath,
    required String backPath,
    String? fullName,
  }) async {
    return FirestoreSocialService.uploadIdCard(
      frontPath: frontPath,
      backPath: backPath,
      fullName: fullName,
    );
  }

  // Upload du selfie pour vérification
  static Future<Map<String, dynamic>> uploadSelfieVerification({
    required String selfiePath,
  }) async {
    return FirestoreSocialService.uploadSelfieVerification(
      selfiePath: selfiePath,
    );
  }

  static Stream<List<Map<String, dynamic>>> watchVerificationRequests({
    List<String> statuses = const ['pending'],
  }) {
    return FirestoreSocialService.watchVerificationRequests(statuses: statuses);
  }

  static Future<void> reviewVerificationRequest({
    required String userUid,
    required bool approve,
    String? reason,
  }) {
    return FirestoreSocialService.reviewVerificationRequest(
      userUid: userUid,
      approve: approve,
      reason: reason,
    );
  }

  // ============ STORIES - Use Firebase ============

  // Redirect to FirestoreSocialService for stories
  static Future<List<StoryGroup>> getStories() async {
    debugPrint('[UserService] getStories: Utilisation de Firebase');
    return FirestoreSocialService.getStories();
  }

  static Future<Story?> createStory({
    required String filePath,
    required String mediaType,
  }) async {
    debugPrint('[UserService] createStory: Utilisation de Firebase');
    return FirestoreSocialService.createStory(
      filePath: filePath,
      mediaType: mediaType,
    );
  }

  static Future<void> viewStory(int storyId) async {
    return FirestoreSocialService.viewStory(storyId);
  }

  static Future<void> deleteStory(int storyId) async {
    return FirestoreSocialService.deleteStory(storyId);
  }
}
