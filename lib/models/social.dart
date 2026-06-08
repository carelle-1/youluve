import '../utils/encoding_helper.dart';

class UserSummary {
  final int id;
  
  // UID Firebase de l'utilisateur
  final String? uid;

  final String email;

  final String firstName;

  final String lastName;

  final String? gender;

  final String? profileImageUrl;
  final String? coverImageUrl;
  final bool isOnline;
  final bool isVerified;
  final String? interest;
  final String? geminiPersonalityText; // Texte de personnalité généré par Gemini
  final String? createdAt;

  UserSummary({
    required this.id,
    
    this.uid,

    required this.email,

    required this.firstName,

    required this.lastName,

    this.gender,

    this.profileImageUrl,
    this.coverImageUrl,
    this.isOnline = false,
    this.isVerified = false,
    this.interest,
    this.geminiPersonalityText,
    this.createdAt,
  });

  factory UserSummary.fromJson(Map<String, dynamic> json) {
    String? interestValue;
    const interestKeys = [
      'interest',
      'personality_text',
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
    ];
    for (final key in interestKeys) {
      if (json.containsKey(key)) {
        final raw = json[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            interestValue = value;
            break;
          }
        }
      }
    }
    
    // Extraire le texte de personnalité Gemini
    String? geminiValue;
    const geminiKeys = [
      'personality_gemini',
      'gemini_personality',
      'gemini_personality_text',
      'ai_personality_text',
      'generated_personality',
    ];
    for (final key in geminiKeys) {
      if (json.containsKey(key)) {
        final raw = json[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            geminiValue = value;
            break;
          }
        }
      }
    }
    
    // Extraire la date de création depuis plusieurs champs possibles
    String? createdAtValue;
    const createdAtKeys = [
      'created_at',
      'createdAt',
      'date_joined',
      'date_joined_at',
      'registration_date',
    ];
    for (final key in createdAtKeys) {
      if (json.containsKey(key)) {
        final raw = json[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            createdAtValue = value;
            break;
          }
        }
      }
    }
    
    return UserSummary(
      id: json['id'] ?? 0,
      
      uid: json['uid']?.toString(),

      email: (json['email'] ?? '').toString(),

      firstName: EncodingHelper.fixEncoding((json['first_name'] ?? '').toString()),

      lastName: EncodingHelper.fixEncoding((json['last_name'] ?? '').toString()),

      gender: json['gender']?.toString(),

      profileImageUrl: (json['profile_image_url'] ?? json['profile_image'])
          ?.toString(),
      coverImageUrl: (json['cover_image_url'] ?? json['cover_image'])
          ?.toString(),
      isOnline: json['is_online'] ?? false,
      isVerified: json['is_verified'] == true || json['verified'] == true,
      interest: interestValue != null ? EncodingHelper.fixEncoding(interestValue) : null,
      geminiPersonalityText: geminiValue != null ? EncodingHelper.fixEncoding(geminiValue) : null,
      createdAt: createdAtValue,
    );
  }
}

class Invitation {
  final int id;

  final UserSummary fromUser;

  final UserSummary toUser;

  final String status;

  Invitation({
    required this.id,

    required this.fromUser,

    required this.toUser,

    required this.status,
  });

  factory Invitation.fromJson(Map<String, dynamic> json) {
    return Invitation(
      id: json['id'] ?? 0,

      fromUser: UserSummary.fromJson(
        (json['from_user'] as Map?)?.cast<String, dynamic>() ??
            <String, dynamic>{},
      ),

      toUser: UserSummary.fromJson(
        (json['to_user'] as Map?)?.cast<String, dynamic>() ??
            <String, dynamic>{},
      ),

      status: (json['status'] ?? '').toString(),
    );
  }
}

class AppNotification {
  final int id;

  final String title;

  final String message;

  final String type;

  final bool isRead;

  final Map<String, dynamic>? data;

  final String createdAt;

  AppNotification({
    required this.id,

    required this.title,

    required this.message,

    required this.type,

    required this.isRead,

    this.data,

    required this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id'] ?? 0,

      title: (json['title'] ?? '').toString(),

      message: (json['message'] ?? '').toString(),

      type: (json['type'] ?? '').toString(),

      isRead: json['is_read'] ?? false,

      data: json['data'] as Map<String, dynamic>?,

      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class MatchScore {
  final int id;

  final UserSummary partner;

  final double? scoreA;

  final double? scoreB;

  final double? scoreGlobal;
  final double? scoreForUser;
  final double? scoreForPartner;

  final String status;

  final bool completedForUser;
  final bool completedForPartner;
  final bool resultSeenForUser;

  final String? scheduledForUser;
  
  // UID Firebase du partenaire
  final String? partnerUid;

  MatchScore({
    required this.id,

    required this.partner,

    this.scoreA,

    this.scoreB,

    this.scoreGlobal,
    this.scoreForUser,
    this.scoreForPartner,

    required this.status,

    required this.completedForUser,
    this.completedForPartner = false,
    this.resultSeenForUser = false,

    this.scheduledForUser,
    
    this.partnerUid,
  });

  factory MatchScore.fromJson(Map<String, dynamic> json) {
    return MatchScore(
      id: json['id'] ?? 0,

      partner: UserSummary.fromJson(json['partner'] ?? {}),

      scoreA: (json['score_a'] as num?)?.toDouble(),

      scoreB: (json['score_b'] as num?)?.toDouble(),

      scoreGlobal: (json['score_global'] as num?)?.toDouble(),
      scoreForUser: (json['score_for_user'] as num?)?.toDouble(),
      scoreForPartner: (json['score_for_partner'] as num?)?.toDouble(),

      status: (json['status'] ?? '').toString(),

      completedForUser: json['completed_for_user'] ?? false,
      completedForPartner: json['completed_for_partner'] ?? false,
      resultSeenForUser: json['result_seen_for_user'] == true,

      scheduledForUser: json['scheduled_for_user']?.toString(),
      
      partnerUid: json['partner_uid']?.toString(),
    );
  }
}

class AdminUser {
  final int id;

  final String email;

  final String firstName;

  final String lastName;

  final String phone;

  final String birthDate;

  final String gender;

  final String role;

  final bool isActive;

  AdminUser({
    required this.id,

    required this.email,

    required this.firstName,

    required this.lastName,

    required this.phone,

    required this.birthDate,

    required this.gender,

    required this.role,

    required this.isActive,
  });

  factory AdminUser.fromJson(Map<String, dynamic> json) {
    return AdminUser(
      id: json['id'] ?? 0,

      email: (json['email'] ?? '').toString(),

      firstName: EncodingHelper.fixEncoding((json['first_name'] ?? '').toString()),

      lastName: EncodingHelper.fixEncoding((json['last_name'] ?? '').toString()),

      phone: (json['phone'] ?? '').toString(),

      birthDate: (json['birth_date'] ?? '').toString(),

      gender: (json['gender'] ?? '').toString(),

      role: (json['role'] ?? '').toString(),

      isActive: json['is_active'] ?? true,
    );
  }
}

class AdminInfo {
  final String id;
  final String title;
  final String content;
  final String createdAt;
  final String updatedAt;
  final int durationHours;
  final String expiresAt;

  AdminInfo({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    required this.durationHours,
    required this.expiresAt,
  });

  factory AdminInfo.fromJson(Map<String, dynamic> json) {
    return AdminInfo(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      durationHours: (json['duration_hours'] as num?)?.toInt() ?? 0,
      expiresAt: (json['expires_at'] ?? '').toString(),
    );
  }
}

class Friend {
  final int id;

  // UID Firebase de l'ami
  final String? uid;

  final String email;

  final String firstName;

  final String lastName;

  final String? gender;

  final String? profileImageUrl;

  final String? coverImageUrl;

  final double? scoreGlobal;

  final bool isOnline;

  final bool isVerified;

  final bool canChat;
  
  // Profil de personnalité de l'ami
  final String? interest;

  Friend({
    required this.id,

    this.uid,

    required this.email,

    required this.firstName,

    required this.lastName,

    this.gender,

    this.profileImageUrl,

    this.coverImageUrl,

    this.scoreGlobal,

    required this.isOnline,

    this.isVerified = false,

    required this.canChat,
    
    this.interest,
  });

  factory Friend.fromJson(Map<String, dynamic> json) {
    // Extraire l'intérêt depuis plusieurs champs possibles
    String? interestValue;
    const interestKeys = [
      'interest',
      'personality_text',
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
      'personality',
      'personality_gemini',
      'gemini_personality_text',
    ];
    for (final key in interestKeys) {
      if (json.containsKey(key)) {
        final raw = json[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            interestValue = value;
            break;
          }
        }
      }
    }
    
    return Friend(
      id: json['id'] ?? 0,

      uid: json['uid']?.toString(),

      email: (json['email'] ?? '').toString(),

      firstName: EncodingHelper.fixEncoding((json['first_name'] ?? '').toString()),

      lastName: EncodingHelper.fixEncoding((json['last_name'] ?? '').toString()),

      gender: json['gender']?.toString(),

      profileImageUrl: (json['profile_image_url'] ?? json['profile_image'])
          ?.toString(),

      coverImageUrl: (json['cover_image_url'] ?? json['cover_image'])
          ?.toString(),

      scoreGlobal: (json['score_global'] as num?)?.toDouble(),

      isOnline: json['is_online'] ?? false,

      isVerified: json['is_verified'] == true || json['verified'] == true,

      canChat: json['can_chat'] ?? false,
      
      interest: interestValue != null ? EncodingHelper.fixEncoding(interestValue) : null,
    );
  }
}

class Conversation {
  final int id;

  final UserSummary partner;

  final String? lastMessage;

  final String? lastMessageTime;

  Conversation({
    required this.id,

    required this.partner,

    this.lastMessage,

    this.lastMessageTime,
  });

  factory Conversation.fromJson(Map<String, dynamic> json) {
    final last = json['last_message'];

    return Conversation(
      id: json['id'] ?? 0,

      partner: UserSummary.fromJson(json['partner'] ?? {}),

      lastMessage: last != null ? (last['text'] ?? '').toString() : null,

      lastMessageTime: last != null
          ? (last['created_at'] ?? '').toString()
          : null,
    );
  }
}

class ChatMessage {
  final int id;

  final int senderId;

  final String text;

  final String createdAt;

  final String? mediaUrl;

  final String? mediaType;

  ChatMessage({
    required this.id,

    required this.senderId,

    required this.text,

    required this.createdAt,

    this.mediaUrl,

    this.mediaType,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] ?? 0,

      senderId: json['sender_id'] ?? (json['sender']?['id'] ?? 0),

      text: (json['text'] ?? '').toString(),

      createdAt: (json['created_at'] ?? '').toString(),

      mediaUrl: (json['media_url'] ?? json['media'])?.toString(),

      mediaType: (json['media_type'] ?? 'text').toString(),
    );
  }
}

class PostItem {
  final int id;

  final UserSummary user;

  final String caption;

  final String mediaUrl;

  final String mediaType;

  final int likesCount;

  final int commentsCount;

  final bool liked;

  final String createdAt;

  PostItem({
    required this.id,

    required this.user,

    required this.caption,

    required this.mediaUrl,

    required this.mediaType,

    required this.likesCount,

    required this.commentsCount,

    required this.liked,

    required this.createdAt,
  });

  factory PostItem.fromJson(Map<String, dynamic> json) {
    return PostItem(
      id: json['id'] ?? 0,

      user: UserSummary.fromJson(json['user'] ?? {}),

      caption: (json['caption'] ?? '').toString(),

      mediaUrl: (json['media_url'] ?? json['media'] ?? '').toString(),

      mediaType: (json['media_type'] ?? 'image').toString(),

      likesCount: json['likes_count'] ?? 0,

      commentsCount: json['comments_count'] ?? 0,

      liked: json['liked'] ?? false,

      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class PostComment {
  final int id;

  final UserSummary user;
  final String? uid;
  final int? userId;

  final String text;

  final String createdAt;

  PostComment({
    required this.id,

    required this.user,
    this.uid,
    this.userId,

    required this.text,

    required this.createdAt,
  });

  factory PostComment.fromJson(Map<String, dynamic> json) {
    return PostComment(
      id: json['id'] ?? 0,

      user: UserSummary.fromJson(json['user'] ?? {}),
      uid: json['uid']?.toString(),
      userId: (json['user_id'] as num?)?.toInt(),

      text: (json['text'] ?? '').toString(),

      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class Story {
  final int id;
  final int userId;
  final UserSummary user;
  final String mediaUrl;
  final String mediaType;
  final String createdAt;
  final bool isViewed;
  final int viewsCount;

  Story({
    required this.id,
    required this.userId,
    required this.user,
    required this.mediaUrl,
    required this.mediaType,
    required this.createdAt,
    this.isViewed = false,
    this.viewsCount = 0,
  });

  factory Story.fromJson(Map<String, dynamic> json) {
    return Story(
      id: json['id'] ?? 0,
      userId: json['user_id'] ?? 0,
      user: UserSummary.fromJson(json['user'] ?? {}),
      mediaUrl: (json['media_url'] ?? json['media'] ?? '').toString(),
      mediaType: (json['media_type'] ?? 'image').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      isViewed: json['is_viewed'] ?? false,
      viewsCount: json['views_count'] ?? 0,
    );
  }
}

class StoryGroup {
  final UserSummary user;
  final List<Story> stories;
  final bool hasUnviewedStories;

  StoryGroup({
    required this.user,
    required this.stories,
    required this.hasUnviewedStories,
  });
}
