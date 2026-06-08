// lib/config/endpoints.dart

class Endpoints {
  // URL de l'interface d'administration web (production)
  static String adminWebUrl = 'https://admin.youluve.app';
  // Lien public de téléchargement (à pointer vers votre domaine de prod)
  static String appDownloadUrl = 'https://youluve.app/download';

  // Stores (à renseigner avec vos identifiants réels en production)
  static String androidPackageId = 'youluve.com';
  static String iosAppId = '0000000000';

  static String get playStoreUrl =>
      'https://play.google.com/store/apps/details?id=$androidPackageId';

  static String get appStoreUrl => 'https://apps.apple.com/app/id$iosAppId';

  // URL de base - À MODIFIER AVEC VOTRE IP

  // static String baseUrl = 'http://192.168.1.194:8000/api/auth';
  static String baseUrl = 'http://192.168.71.89:8000/api/auth';

  // Pour émulateur Android : 'http://10.0.2.2:8000/api/auth'

  // Pour émulateur iOS : 'http://localhost:8000/api/auth'

  // Pour web : 'http://localhost:8000/api/auth'

  // Routes d'authentification

  static String get register => '$baseUrl/register/';

  static String get login => '$baseUrl/login/';

  static String get firebaseLogin => '$baseUrl/firebase-login/';

  static String get profile => '$baseUrl/profile/';

  static String get checkAge => '$baseUrl/check-age/';

  static String get refreshToken => '$baseUrl/refresh/';

  // Utilisateurs / Profil

  static String get users => '$baseUrl/users/';

  static String get profileQuestionnaire => '$baseUrl/profile/questionnaire/';

  static String get profileAnswers => '$baseUrl/profile/answers/';

  static String get invitations => '$baseUrl/invitations/';

  static String invitationRespond(int id) =>
      '$baseUrl/invitations/$id/respond/';

  static String get notifications => '$baseUrl/notifications/';

  static String notificationRead(int id) => '$baseUrl/notifications/$id/read/';

  static String get fcmDeviceToken => '$baseUrl/devices/fcm-token/';

  static String get matches => '$baseUrl/matches/';

  static String matchQuestionnaire(int id) =>
      '$baseUrl/matches/$id/questionnaire/';

  static String matchAnswers(int id) => '$baseUrl/matches/$id/answers/';

  static String matchSchedule(int id) => '$baseUrl/matches/$id/schedule/';

  static String get customQuestions => '$baseUrl/profile/custom-questions/';

  static String customQuestionDetail(int id) =>
      '$baseUrl/profile/custom-questions/$id/';

  static String get friends => '$baseUrl/friends/';

  static String get chatConversations => '$baseUrl/chat/conversations/';

  static String chatMessages(int id) =>
      '$baseUrl/chat/conversations/$id/messages/';

  static String get adminUsers => '$baseUrl/admin/users/';

  static String adminUserDetail(int id) => '$baseUrl/admin/users/$id/';

  static String get posts => '$baseUrl/posts/';

  static String get stories => '$baseUrl/stories/';

  static String userPosts(int id) => '$baseUrl/users/$id/posts/';

  static String postDetail(int id) => '$baseUrl/posts/$id/';

  static String postLike(int id) => '$baseUrl/posts/$id/like/';

  static String postComments(int id) => '$baseUrl/posts/$id/comments/';

  static String postLikes(int id) => '$baseUrl/posts/$id/likes/';

  static String mediaProxy(String relPath) => '$baseUrl/media/$relPath/';

  // Questionnaire

  // static String get questionnaireBase => 'http://192.168.1.194:8000/api/questionnaire';
  static String get questionnaireBase =>
      'http://192.168.71.89:8000/api/questionnaire';

  static String get categories => '$questionnaireBase/categories/';

  static String get questionnaires => '$questionnaireBase/questionnaires/';

  static String get questions => '$questionnaireBase/questions/';

  static String get choices => '$questionnaireBase/choices/';

  static String get userDelete => '$baseUrl/users/delete/';
}
