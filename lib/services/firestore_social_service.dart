import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/super_admin.dart';
import '../config/media_storage_config.dart';
import '../utils/encoding_helper.dart';
import 'auth_service.dart';
import '../models/questionnaire.dart';
import '../models/social.dart';

class _AuthContext {
  final String uid;
  final int userId;
  final Map<String, dynamic> user;

  _AuthContext({required this.uid, required this.userId, required this.user});
}

class FirestoreSocialService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instance;

  static CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('users');
  static CollectionReference<Map<String, dynamic>> get _invitations =>
      _db.collection('invitations');
  static CollectionReference<Map<String, dynamic>> get _matches =>
      _db.collection('matches');
  static CollectionReference<Map<String, dynamic>> get _conversations =>
      _db.collection('conversations');
  static CollectionReference<Map<String, dynamic>> get _posts =>
      _db.collection('posts');
  static CollectionReference<Map<String, dynamic>> get _matchQuestionnaires =>
      _db.collection('match_questionnaires');
  static CollectionReference<Map<String, dynamic>> get _profileQuestionnaires =>
      _db.collection('profile_questionnaires');
  static CollectionReference<Map<String, dynamic>> get _questionnaires =>
      _db.collection('questionnaires');
  static CollectionReference<Map<String, dynamic>> get _stories =>
      _db.collection('stories');
  static CollectionReference<Map<String, dynamic>> get _adminInfos =>
      _db.collection('admin_infos');
  static CollectionReference<Map<String, dynamic>> get _personalityTemplates =>
      _db.collection('personality_templates');

  static int _uidToStableInt(String uid) {
    var hash = 0;
    for (final c in uid.codeUnits) {
      hash = ((hash * 31) + c) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static String _iso(dynamic value) {
    if (value == null) return '';
    if (value is Timestamp) return value.toDate().toIso8601String();
    return value.toString();
  }

  static String _pairKey(int a, int b) {
    final list = [a, b]..sort();
    return '${list[0]}_${list[1]}';
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static DateTime _asDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.tryParse(value?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  static String _legacyBucketFromProjectId() {
    final projectId = Firebase.app().options.projectId;
    if (projectId.isEmpty) return '';
    return '$projectId.appspot.com';
  }

  static String _modernBucketFromProjectId() {
    final projectId = Firebase.app().options.projectId;
    if (projectId.isEmpty) return '';
    return '$projectId.firebasestorage.app';
  }

  static String _normalizeBucket(String? bucket) {
    var out = (bucket ?? '').trim();
    if (out.startsWith('gs://')) {
      out = out.substring(5);
    }
    if (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static List<String> _candidateBuckets() {
    final fromConfig = _normalizeBucket(
      MediaStorageConfig.firebaseStorageBucket,
    );
    final fromOptions = _normalizeBucket(Firebase.app().options.storageBucket);
    final legacy = _normalizeBucket(_legacyBucketFromProjectId());
    final modern = _normalizeBucket(_modernBucketFromProjectId());
    final out = <String>[];
    // Prefer legacy appspot bucket first on mobile; some projects still map only this one.
    for (final b in [fromConfig, legacy, fromOptions, modern]) {
      if (b.isNotEmpty && !out.contains(b)) {
        out.add(b);
      }
    }
    return out;
  }

  static Future<String> _uploadFileWithFallback({
    required String storagePath,
    required String localFilePath,
  }) async {
    final file = File(localFilePath);
    FirebaseException? lastFirebaseError;
    Exception? lastGenericError;

    // Debug: Log configuration
    debugPrint(
      '[UPLOAD] preferCloudinary: ${MediaStorageConfig.preferCloudinary}',
    );
    debugPrint(
      '[UPLOAD] isCloudinaryEnabled: ${MediaStorageConfig.isCloudinaryEnabled}',
    );
    debugPrint(
      '[UPLOAD] cloudinaryCloudName: ${MediaStorageConfig.cloudinaryCloudName}',
    );
    debugPrint(
      '[UPLOAD] cloudinaryUploadPreset: ${MediaStorageConfig.cloudinaryUploadPreset}',
    );

    if (MediaStorageConfig.preferCloudinary &&
        MediaStorageConfig.isCloudinaryEnabled) {
      debugPrint('[UPLOAD] Trying Cloudinary first...');
      try {
        final url = await _uploadToCloudinary(
          storagePath: storagePath,
          localFilePath: localFilePath,
        );
        debugPrint('[UPLOAD] Cloudinary upload successful: $url');
        return url;
      } catch (e) {
        debugPrint('[UPLOAD] Cloudinary upload failed: $e');
        lastGenericError = Exception('Cloudinary upload failed: $e');
      }
    } else {
      debugPrint(
        '[UPLOAD] Skipping Cloudinary - preferCloudinary=${MediaStorageConfig.preferCloudinary}, isCloudinaryEnabled=${MediaStorageConfig.isCloudinaryEnabled}',
      );
    }

    debugPrint('[UPLOAD] Trying Firebase Storage (default bucket)...');

    try {
      debugPrint('[UPLOAD] Trying default Firebase Storage...');
      final ref = _storage.ref(storagePath);
      await ref.putFile(file);
      return await ref.getDownloadURL();
    } on FirebaseException catch (e) {
      debugPrint(
        '[UPLOAD] Default Firebase Storage failed: ${e.code} - ${e.message}',
      );
      lastFirebaseError = e;
    } on Exception catch (e) {
      debugPrint('[UPLOAD] Default Firebase Storage exception: $e');
      lastGenericError = e;
    }

    for (final bucket in _candidateBuckets()) {
      debugPrint('[UPLOAD] Trying Firebase Storage bucket: gs://$bucket');
      try {
        final fallback = FirebaseStorage.instanceFor(bucket: 'gs://$bucket');
        final ref = fallback.ref(storagePath);
        await ref.putFile(file);
        return await ref.getDownloadURL();
      } on FirebaseException catch (e) {
        debugPrint('[UPLOAD] Bucket $bucket failed: ${e.code} - ${e.message}');
        lastFirebaseError = e;
        final code = e.code.toLowerCase();
        final msg = (e.message ?? '').toLowerCase();
        final shouldTryNext =
            code == 'object-not-found' ||
            code == 'bucket-not-found' ||
            code == 'unknown' ||
            code == 'unauthenticated' ||
            code == 'unauthorized' ||
            code == 'permission-denied' ||
            msg.contains('not found') ||
            msg.contains('terminated the upload session') ||
            msg.contains('unauthorized') ||
            msg.contains('permission');
        if (!shouldTryNext) {
          rethrow;
        }
      } on Exception catch (e) {
        debugPrint('[UPLOAD] Bucket $bucket exception: $e');
        lastGenericError = e;
      }
    }

    // Final fallback for projects without Firebase Storage billing/bucket.
    if (MediaStorageConfig.isCloudinaryEnabled) {
      debugPrint('[UPLOAD] Final fallback: Trying Cloudinary...');
      try {
        final url = await _uploadToCloudinary(
          storagePath: storagePath,
          localFilePath: localFilePath,
        );
        debugPrint('[UPLOAD] Final Cloudinary fallback successful: $url');
        return url;
      } catch (e) {
        debugPrint('[UPLOAD] Final Cloudinary fallback failed: $e');
        lastGenericError = Exception('Cloudinary upload failed: $e');
      }
    }

    final extra = lastFirebaseError != null
        ? 'Dernière erreur Firebase: ${lastFirebaseError.code} ${lastFirebaseError.message ?? ''}'
        : (lastGenericError?.toString() ?? '');
    throw Exception(
      'Media upload failed. No available provider could upload the file. '
      'Cloudinary first is ${MediaStorageConfig.preferCloudinary}. '
      'Configure Cloudinary via --dart-define CLOUDINARY_CLOUD_NAME and CLOUDINARY_UPLOAD_PRESET '
      'or set defaults in media_storage_config.dart. '
      'Firebase can be forced with --dart-define FIREBASE_STORAGE_BUCKET=... . $extra',
    );
  }

  static Future<String> _uploadToCloudinary({
    required String storagePath,
    required String localFilePath,
    String resourceType = 'auto',
  }) async {
    final cloudName = MediaStorageConfig.cloudinaryCloudName.trim();
    final preset = MediaStorageConfig.cloudinaryUploadPreset.trim();
    if (cloudName.isEmpty || preset.isEmpty) {
      throw Exception('Cloudinary is not configured.');
    }

    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = preset
      ..fields['public_id'] = storagePath
      ..files.add(await http.MultipartFile.fromPath('file', localFilePath));

    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('HTTP ${streamed.statusCode}: $body');
    }

    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      final secureUrl = (decoded['secure_url'] ?? '').toString();
      if (secureUrl.isNotEmpty) return secureUrl;
      final url = (decoded['url'] ?? '').toString();
      if (url.isNotEmpty) return url;
    }
    throw Exception('Invalid Cloudinary response: $body');
  }

  static String _resourceTypeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.3gp') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.mkv')) {
      return 'video';
    }
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.heic') ||
        lower.endsWith('.heif')) {
      return 'image';
    }
    return 'auto';
  }

  static Future<_AuthContext> _requireAuth() async {
    User? user = FirebaseAuth.instance.currentUser;

    // On some devices currentUser may still be null for a short moment after app restore.
    if (user == null) {
      try {
        user = await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(Duration(seconds: 2));
      } catch (_) {
        // Ignore, fallback to local session below.
      }
    }

    if (user != null) {
      final snap = await _users.doc(user.uid).get();
      final data = (snap.data() ?? <String, dynamic>{});
      final userId = _asInt(data['id']) == 0
          ? _uidToStableInt(user.uid)
          : _asInt(data['id']);
      if (_asInt(data['id']) == 0) {
        await _users.doc(user.uid).set({
          'id': userId,
          'uid': user.uid,
        }, SetOptions(merge: true));
        data['id'] = userId;
        data['uid'] = user.uid;
      }
      return _AuthContext(uid: user.uid, userId: userId, user: data);
    }

    throw Exception(
      'Session Firebase introuvable. Reconnectez-vous puis reessayez.',
    );
  }

  static Future<User?> _waitForFirebaseUser({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final existing = FirebaseAuth.instance.currentUser;
    if (existing != null) return existing;
    try {
      final restored = await FirebaseAuth.instance
          .authStateChanges()
          .firstWhere((u) => u != null)
          .timeout(timeout);
      return restored;
    } catch (_) {
      return FirebaseAuth.instance.currentUser;
    }
  }

  static Future<_AuthContext> _requireAuthForWrite() async {
    final user = await _waitForFirebaseUser();
    if (user != null) {
      // Try a fresh token first, but do not fail hard if refresh fails.
      try {
        await user.getIdToken(true);
      } catch (_) {}

      final snap = await _users.doc(user.uid).get();
      final data = (snap.data() ?? <String, dynamic>{});
      final userId = _asInt(data['id']) == 0
          ? _uidToStableInt(user.uid)
          : _asInt(data['id']);
      if (_asInt(data['id']) == 0) {
        await _users.doc(user.uid).set({
          'id': userId,
          'uid': user.uid,
        }, SetOptions(merge: true));
        data['id'] = userId;
        data['uid'] = user.uid;
      }
      return _AuthContext(uid: user.uid, userId: userId, user: data);
    }

    // If no Firebase user is available, do not continue with cached-only identity.
    return _requireAuth();
  }

  static Map<String, dynamic> _userSummary(
    Map<String, dynamic> userData,
    String uid,
  ) {
    String? interestValue;
    const interestKeys = [
      'interest',
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
    ];
    for (final key in interestKeys) {
      if (userData.containsKey(key)) {
        final raw = userData[key];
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
      if (userData.containsKey(key)) {
        final raw = userData[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            geminiValue = value;
            break;
          }
        }
      }
    }

    return {
      'id': _asInt(userData['id']) == 0
          ? _uidToStableInt(uid)
          : _asInt(userData['id']),
      'uid': uid,
      'email': (userData['email'] ?? '').toString(),
      'first_name': (userData['first_name'] ?? '').toString(),
      'last_name': (userData['last_name'] ?? '').toString(),
      'gender': userData['gender']?.toString(),
      'profile_image_url':
          (userData['profile_image_url'] ?? userData['profile_image'])
              ?.toString(),
      'cover_image_url':
          (userData['cover_image_url'] ?? userData['cover_image'])?.toString(),
      'is_online': userData['is_online'] == true,
      'is_verified':
          userData['is_verified'] == true || userData['verified'] == true,
      if (interestValue != null) 'interest': interestValue,
      if (geminiValue != null) 'personality_gemini': geminiValue,
    };
  }

  static Future<Map<String, dynamic>> _userById(int userId) async {
    final q = await _users.where('id', isEqualTo: userId).limit(1).get();
    if (q.docs.isEmpty) {
      throw Exception('Utilisateur introuvable');
    }
    return q.docs.first.data();
  }

  static Future<Map<String, dynamic>> _userByUid(String uid) async {
    final snap = await _users.doc(uid).get();
    if (!snap.exists || snap.data() == null) {
      throw Exception('Utilisateur introuvable');
    }
    final data = snap.data()!;
    if (data['is_deleted'] == true) {
      throw Exception('Utilisateur supprimé');
    }
    return data;
  }

  static Future<int> _nextId(String name) async {
    final ref = _db.collection('_meta').doc('counters');
    return _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data() ?? <String, dynamic>{};
      final current = _asInt(data[name]);
      final next = current + 1;
      tx.set(ref, {name: next}, SetOptions(merge: true));
      return next;
    });
  }

  static Future<void> _addNotification({
    required String targetUid,
    required String title,
    required String message,
    required String type,
    Map<String, dynamic>? data,
  }) async {
    final id = await _nextId('notification');
    final ref = _users
        .doc(targetUid)
        .collection('notifications')
        .doc(id.toString());
    await ref.set({
      'id': id,
      'title': title,
      'message': message,
      'type': type,
      'is_read': false,
      'data': data ?? <String, dynamic>{},
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  static Future<List<UserSummary>> getUsers() async {
    final me = await _requireAuth();
    final snap = await _users.get();
    final users = snap.docs
        .map((d) => d.data())
        .where((u) => (u['uid'] ?? '').toString() != me.uid)
        .where((u) => u['is_active'] != false)
        .where((u) => u['is_deleted'] != true)
        .map(
          (u) {
            // Apply encoding fix to user data before creating UserSummary
            final fixedData = EncodingHelper.fixMapEncoding(u);
            return UserSummary.fromJson(
              _userSummary(fixedData, (u['uid'] ?? '').toString()),
            );
          },
        )
        .toList();
    return users;
  }

  /// Récupère le profil d'un utilisateur par son ID (incluant le champ 'interest')
  /// Utile pour afficher les données de personnalité aux autres utilisateurs
  static Future<Map<String, dynamic>?> getUserProfileById(int userId) async {
    try {
      debugPrint(
        '[FirestoreSocialService] getUserProfileById recherche pour userId: $userId',
      );

      // D'abord, essayer de trouver l'UID Firebase à partir de l'ID utilisateur
      // On parcourt tous les utilisateurs pour trouver celui avec le bon ID
      final allDocs = await _users.get();
      String? foundUid;

      for (final doc in allDocs.docs) {
        final data = doc.data();
        final docId = data['id'];
        final docUserId = data['user_id'];

        // Stocker l'UID si on le trouve
        if (docId == userId || docUserId == userId) {
          foundUid = doc.id; // Document ID = Firebase UID
          debugPrint(
            '[FirestoreSocialService] UID Firebase trouvé: $foundUid pour userId: $userId',
          );
          break;
        }
      }

      // Si on a trouvé l'UID, récupérer le profil directement par UID
      if (foundUid != null) {
        final profileDoc = await _users.doc(foundUid).get();
        if (profileDoc.exists && profileDoc.data() != null) {
          debugPrint(
            '[FirestoreSocialService] Profil trouvé par UID: $foundUid, clés: ${profileDoc.data()!.keys.toList()}',
          );
          return profileDoc.data();
        }
      }

      // Fallback: Chercher par champ 'id' (ID Django)
      var q = await _users.where('id', isEqualTo: userId).limit(1).get();
      if (q.docs.isNotEmpty) {
        final data = q.docs.first.data();
        debugPrint(
          '[FirestoreSocialService] Profil trouvé par id, clés: ${data.keys.toList()}',
        );
        return data;
      }

      // Fallback 2: Chercher par champ 'user_id' alternatif
      q = await _users.where('user_id', isEqualTo: userId).limit(1).get();
      if (q.docs.isNotEmpty) {
        final data = q.docs.first.data();
        debugPrint(
          '[FirestoreSocialService] Profil trouvé par user_id, clés: ${data.keys.toList()}',
        );
        return data;
      }

      // Fallback 3: Recherche exhaustive (déjà faite au début, mais garde pour compatibilité)
      debugPrint(
        '[FirestoreSocialService] Recherche exhaustive dans Firestore',
      );
      for (final doc in allDocs.docs) {
        final data = doc.data();
        final docId = data['id'];
        final docUserId = data['user_id'];
        if (docId == userId || docUserId == userId) {
          debugPrint(
            '[FirestoreSocialService] Profil trouvé par recherche exhaustive, clés: ${data.keys.toList()}',
          );
          return data;
        }
      }

      debugPrint(
        '[FirestoreSocialService] Aucun profil trouvé pour userId: $userId',
      );
    } catch (e) {
      debugPrint('[FirestoreSocialService] getUserProfileById error: $e');
    }
    return null;
  }

  /// Récupère les réponses du profil de personnalité d'un utilisateur par son ID de base de données
  static Future<List<Map<String, dynamic>>> getUserProfileAnswers(
    int userId,
  ) async {
    try {
      debugPrint(
        '[FirestoreSocialService] getUserProfileAnswers pour userId: $userId',
      );

      // D'abord, récupérer l'UID de l'utilisateur à partir de son ID
      final userDoc = await getUserProfileById(userId);
      if (userDoc == null) {
        debugPrint(
          '[FirestoreSocialService] userDoc est null pour userId: $userId',
        );
        return [];
      }

      final uid = (userDoc['uid'] ?? '').toString();
      debugPrint('[FirestoreSocialService] UID trouvé: $uid');
      if (uid.isEmpty) {
        debugPrint('[FirestoreSocialService] UID est vide');
        return [];
      }

      // Récupérer les réponses du profil
      final snap = await _users
          .doc(uid)
          .collection('profile')
          .doc('answers')
          .get();

      debugPrint(
        '[FirestoreSocialService] Document answers existe: ${snap.exists}',
      );

      if (snap.exists && snap.data() != null) {
        final data = snap.data()!;
        debugPrint(
          '[FirestoreSocialService] Données answers: ${data.keys.toList()}',
        );
        final answers = ((data['answers'] as List?) ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        debugPrint(
          '[FirestoreSocialService] Nombre de réponses: ${answers.length}',
        );
        return answers;
      }
    } catch (e) {
      debugPrint('[FirestoreSocialService] getUserProfileAnswers error: $e');
    }
    return [];
  }

  /// Récupère les réponses du profil de personnalité par UID Firebase
  static Future<List<Map<String, dynamic>>> getUserProfileAnswersByUid(
    String uid,
  ) async {
    try {
      debugPrint(
        '[FirestoreSocialService] getUserProfileAnswersByUid pour uid: $uid',
      );

      // Récupérer les réponses du profil directement par UID
      final snap = await _users
          .doc(uid)
          .collection('profile')
          .doc('answers')
          .get();

      debugPrint(
        '[FirestoreSocialService] Document answers existe: ${snap.exists}',
      );

      if (snap.exists && snap.data() != null) {
        final data = snap.data()!;
        debugPrint(
          '[FirestoreSocialService] Données answers: ${data.keys.toList()}',
        );
        final answers = ((data['answers'] as List?) ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        debugPrint(
          '[FirestoreSocialService] Nombre de réponses: ${answers.length}',
        );
        return answers;
      }
    } catch (e) {
      debugPrint(
        '[FirestoreSocialService] getUserProfileAnswersByUid error: $e',
      );
    }
    return [];
  }

  /// Récupère le profil d'un utilisateur par son UID Firebase
  static Future<Map<String, dynamic>?> getUserProfileByUid(String uid) async {
    try {
      debugPrint('[FirestoreSocialService] getUserProfileByUid pour uid: $uid');

      final snap = await _users.doc(uid).get();
      if (snap.exists && snap.data() != null) {
        final data = snap.data()!;
        debugPrint(
          '[FirestoreSocialService] Profil trouvé, clés: ${data.keys.toList()}',
        );
        return data;
      }
      debugPrint('[FirestoreSocialService] Profil non trouvé pour uid: $uid');
    } catch (e) {
      debugPrint('[FirestoreSocialService] getUserProfileByUid error: $e');
    }
    return null;
  }

  /// Récupère le profil Firestore de l'utilisateur connecté.
  static Future<Map<String, dynamic>?> getCurrentUserProfile() async {
    try {
      final me = await _requireAuth();
      final snap = await _users.doc(me.uid).get();
      if (snap.exists && snap.data() != null) {
        return snap.data();
      }
    } catch (e) {
      debugPrint('[FirestoreSocialService] getCurrentUserProfile error: $e');
    }
    return null;
  }

  static Future<void> setMyPresence(bool isOnline) async {
    try {
      final me = await _requireAuth();
      await _users.doc(me.uid).set({
        'is_online': isOnline,
        'last_seen': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Presence is best-effort.
    }
  }

  static Future<Map<String, dynamic>> uploadProfileImage(
    String filePath,
  ) async {
    final me = await _requireAuthForWrite();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = await _uploadFileWithFallback(
      storagePath: 'users/${me.uid}/profile_$ts.jpg',
      localFilePath: filePath,
    );
    await _users.doc(me.uid).set({
      'profile_image_url': url,
      'profile_image': url,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return {...me.user, 'profile_image_url': url, 'profile_image': url};
  }

  static Future<Map<String, dynamic>> uploadCoverImage(String filePath) async {
    final me = await _requireAuthForWrite();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final url = await _uploadFileWithFallback(
      storagePath: 'users/${me.uid}/cover_$ts.jpg',
      localFilePath: filePath,
    );
    await _users.doc(me.uid).set({
      'cover_image_url': url,
      'cover_image': url,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return {...me.user, 'cover_image_url': url, 'cover_image': url};
  }

  static Future<void> updateProfileFields(Map<String, dynamic> payload) async {
    final me = await _requireAuthForWrite();

    // Préparer les données à sauvegarder en incluant l'ID utilisateur si disponible
    final dataToSave = <String, dynamic>{
      ...payload,
      'updated_at': FieldValue.serverTimestamp(),
      'uid': me.uid, // Toujours inclure l'UID Firebase
    };

    // Si le payload ne contient pas 'id', essayer d'obtenir l'ID depuis le cache
    if (!payload.containsKey('id')) {
      try {
        final cachedUser = await ApiService.getUserData();
        if (cachedUser != null && cachedUser.containsKey('id')) {
          dataToSave['id'] = cachedUser['id'];
        }
      } catch (e) {
        debugPrint(
          '[FirestoreSocialService] Impossible de récupérer l\'ID utilisateur: $e',
        );
      }
    }

    await _users.doc(me.uid).set(dataToSave, SetOptions(merge: true));
    debugPrint(
      '[FirestoreSocialService] Profil mis à jour dans Firestore, clés: ${dataToSave.keys.toList()}',
    );
  }

  static Future<Map<String, dynamic>> getInvitations() async {
    final me = await _requireAuth();
    final receivedQ = await _invitations
        .where('to_uid', isEqualTo: me.uid)
        .get();
    final sentQ = await _invitations.where('from_uid', isEqualTo: me.uid).get();

    List<Invitation> parse(QuerySnapshot<Map<String, dynamic>> q) {
      final docs = q.docs.map((d) => d.data()).toList();
      docs.sort(
        (a, b) => _iso(b['created_at']).compareTo(_iso(a['created_at'])),
      );
      return docs.map((d) {
        final from = (d['from_user'] as Map?)?.cast<String, dynamic>() ?? {};
        final to = (d['to_user'] as Map?)?.cast<String, dynamic>() ?? {};
        return Invitation.fromJson({
          'id': _asInt(d['id']),
          'from_user': from,
          'to_user': to,
          'status': (d['status'] ?? 'pending').toString(),
        });
      }).toList();
    }

    return {'received': parse(receivedQ), 'sent': parse(sentQ)};
  }

  static Future<void> sendInvitation(int toUserId) async {
    final me = await _requireAuth();
    if (toUserId == me.userId) {
      throw Exception('Vous ne pouvez pas vous inviter vous-meme');
    }
    final toUser = await _userById(toUserId);
    final toUid = (toUser['uid'] ?? '').toString();
    if (toUid.isEmpty) throw Exception('Utilisateur cible invalide');

    final pairKey = _pairKey(me.userId, toUserId);
    final existing = await _invitations
        .where('pair_key', isEqualTo: pairKey)
        .get();
    final hasPending = existing.docs.any(
      (d) => (d.data()['status'] ?? 'pending') == 'pending',
    );
    if (hasPending) {
      throw Exception('Une invitation est deja en attente');
    }

    final id = await _nextId('invitation');
    final fromSummary = _userSummary(me.user, me.uid);
    final toSummary = _userSummary(toUser, toUid);
    await _invitations.doc(id.toString()).set({
      'id': id,
      'pair_key': pairKey,
      'from_uid': me.uid,
      'to_uid': toUid,
      'from_user_id': me.userId,
      'to_user_id': toUserId,
      'from_user': fromSummary,
      'to_user': toSummary,
      'status': 'pending',
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });

    await _addNotification(
      targetUid: toUid,
      title: 'Nouvelle invitation',
      message: '${fromSummary['first_name']} vous a envoye une invitation.',
      type: 'invitation',
      data: {'invitation_id': id},
    );
  }

  static Future<Map<String, dynamic>> respondInvitation(
    int invitationId,
    String action,
  ) async {
    final me = await _requireAuth();
    final invSnap = await _invitations.doc(invitationId.toString()).get();
    if (!invSnap.exists || invSnap.data() == null) {
      throw Exception('Invitation introuvable');
    }

    final inv = invSnap.data()!;
    final fromUid = (inv['from_uid'] ?? '').toString();
    final toUid = (inv['to_uid'] ?? '').toString();
    final fromId = _asInt(inv['from_user_id']);
    final toId = _asInt(inv['to_user_id']);

    if (me.uid != fromUid && me.uid != toUid) {
      throw Exception('Action non autorisee');
    }

    if (action == 'canceled') {
      if (me.uid != fromUid) throw Exception('Seul l emetteur peut annuler');
      await _invitations.doc(invitationId.toString()).set({
        'status': 'canceled',
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return {'status': 'canceled'};
    }

    if (action == 'rejected') {
      if (me.uid != toUid) throw Exception('Seul le destinataire peut refuser');
      await _invitations.doc(invitationId.toString()).set({
        'status': 'rejected',
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await _addNotification(
        targetUid: fromUid,
        title: 'Invitation refusee',
        message: 'Votre invitation a ete refusee.',
        type: 'invitation_rejected',
        data: {'invitation_id': invitationId},
      );
      return {'status': 'rejected'};
    }

    if (action != 'accepted') {
      throw Exception('Action invalide');
    }
    if (me.uid != toUid) throw Exception('Seul le destinataire peut accepter');

    final pairKey = _pairKey(fromId, toId);
    final existingMatch = await _matches
        .where('pair_key', isEqualTo: pairKey)
        .limit(1)
        .get();
    int matchId;
    DocumentReference<Map<String, dynamic>> matchRef;

    if (existingMatch.docs.isNotEmpty) {
      final matchDoc = existingMatch.docs.first;
      matchId = _asInt(matchDoc.data()['id']);
      matchRef = matchDoc.reference;
    } else {
      matchId = await _nextId('match');
      matchRef = _matches.doc(matchId.toString());
      await matchRef.set({
        'id': matchId,
        'pair_key': pairKey,
        'user_uids': [fromUid, toUid],
        'user_ids': [fromId, toId],
        'status': 'active',
        'completed_by': <String>[],
        'scores_by_uid': <String, dynamic>{},
        'score_global': null,
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
    }

    await _invitations.doc(invitationId.toString()).set({
      'status': 'accepted',
      'match_id': matchId,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _addNotification(
      targetUid: fromUid,
      title: 'Invitation acceptee',
      message: 'Votre invitation a ete acceptee.',
      type: 'invitation_accepted',
      data: {'invitation_id': invitationId, 'match_id': matchId},
    );

    await matchRef.set({
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final partnerId = me.uid == fromUid ? toId : fromId;
    return {'status': 'accepted', 'match_id': matchId, 'partner_id': partnerId};
  }

  static Questionnaire _buildDefaultMatchQuestionnaire() {
    final now = DateTime.now();
    final category = Category(
      id: 0,
      name: 'Love Match',
      createdAt: now,
      updatedAt: now,
    );
    final questions = [
      Question(
        id: 'q1',
        questionnaireId: 'default',
        text: 'Quel est ton langage amoureux principal ?',
        questionType: 'SINGLE_CHOICE',
        order: 1,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
        choices: [
          Choice(
            id: 'q1c1',
            questionId: 'q1',
            text: 'Mots valorisants',
            value: 1,
            order: 1,
          ),
          Choice(
            id: 'q1c2',
            questionId: 'q1',
            text: 'Temps de qualite',
            value: 1,
            order: 2,
          ),
          Choice(
            id: 'q1c3',
            questionId: 'q1',
            text: 'Cadeaux',
            value: 1,
            order: 3,
          ),
          Choice(
            id: 'q1c4',
            questionId: 'q1',
            text: 'Services rendus',
            value: 1,
            order: 4,
          ),
          Choice(
            id: 'q1c5',
            questionId: 'q1',
            text: 'Contact physique',
            value: 1,
            order: 5,
          ),
        ],
      ),
      Question(
        id: 'q2',
        questionnaireId: 'default',
        text: 'Quelle activite a deux preferes-tu ?',
        questionType: 'TEXT',
        order: 2,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
      ),
      Question(
        id: 'q3',
        questionnaireId: 'default',
        text: 'Quelle est ta vision d une relation durable ?',
        questionType: 'TEXT',
        order: 3,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    return Questionnaire(
      id: 'default',
      title: 'Questionnaire Love Match',
      description: 'Repondez pour calculer votre compatibilite.',
      questionnaireType: 'LOVE',
      category: category,
      isActive: true,
      createdAt: now,
      updatedAt: now,
      questions: questions,
    );
  }

  static Questionnaire _buildDefaultProfileQuestionnaire() {
    final now = DateTime.now();
    final category = Category(
      id: 1,
      name: 'Profil',
      createdAt: now,
      updatedAt: now,
    );
    final questions = [
      Question(
        id: 'p1',
        questionnaireId: 'profile',
        text: 'Quelles qualites recherches-tu chez ton partenaire ?',
        questionType: 'TEXT',
        order: 1,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
      ),
      Question(
        id: 'p2',
        questionnaireId: 'profile',
        text: 'Quelle est ton activite preferee en couple ?',
        questionType: 'TEXT',
        order: 2,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
      ),
      Question(
        id: 'p3',
        questionnaireId: 'profile',
        text: 'Quel style de communication preferes-tu ?',
        questionType: 'SINGLE_CHOICE',
        order: 3,
        isRequired: true,
        createdAt: now,
        updatedAt: now,
        choices: [
          Choice(
            id: 'p3c1',
            questionId: 'p3',
            text: 'Calme et direct',
            value: 1,
            order: 1,
          ),
          Choice(
            id: 'p3c2',
            questionId: 'p3',
            text: 'Romantique',
            value: 1,
            order: 2,
          ),
          Choice(
            id: 'p3c3',
            questionId: 'p3',
            text: 'Humoristique',
            value: 1,
            order: 3,
          ),
          Choice(
            id: 'p3c4',
            questionId: 'p3',
            text: 'Autre',
            value: 1,
            order: 4,
          ),
        ],
      ),
    ];
    return Questionnaire(
      id: 'profile',
      title: 'Questionnaire personnel',
      description: 'Repondez pour completer votre profil.',
      questionnaireType: 'LOVE',
      category: category,
      isActive: true,
      createdAt: now,
      updatedAt: now,
      questions: questions,
    );
  }

  static DateTime _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  static Questionnaire? _questionnaireFromAdminDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final rawQuestions = (data['questions'] as List? ?? []);
    if (rawQuestions.isEmpty) return null;
    final seenIds = <String>{};
    final normalizedQuestions = <Map<String, dynamic>>[];
    for (var i = 0; i < rawQuestions.length; i++) {
      final raw = rawQuestions[i];
      if (raw is! Map) continue;
      final q = Map<String, dynamic>.from(raw.cast<String, dynamic>());
      var qid = (q['id'] ?? '').toString().trim();
      if (qid.isEmpty) {
        qid = 'q_${i + 1}';
      }
      if (seenIds.contains(qid)) {
        qid = '${qid}_$i';
      }
      seenIds.add(qid);
      q['id'] = qid;
      q['questionnaire'] = (q['questionnaire'] ?? doc.id).toString();
      final rawChoices = (q['choices'] as List? ?? []);
      final choices = <Map<String, dynamic>>[];
      for (var cIdx = 0; cIdx < rawChoices.length; cIdx++) {
        final rc = rawChoices[cIdx];
        if (rc is! Map) continue;
        final c = Map<String, dynamic>.from(rc.cast<String, dynamic>());
        var cid = (c['id'] ?? '').toString().trim();
        if (cid.isEmpty) {
          cid = '${qid}_c${cIdx + 1}';
        }
        c['id'] = cid;
        c['question'] = qid;
        c['order'] = _asInt(c['order']);
        c['value'] = _asInt(c['value']);
        choices.add(c);
      }
      q['choices'] = choices;
      q['order'] = _asInt(q['order']);
      normalizedQuestions.add(q);
    }
    final now = DateTime.now().toIso8601String();
    return Questionnaire.fromJson({
      'id': (data['id'] ?? doc.id).toString(),
      'title': (data['title'] ?? 'Questionnaire Love Match').toString(),
      'description': (data['description'] ?? '').toString(),
      'questionnaire_type': (data['questionnaire_type'] ?? 'LOVE').toString(),
      'category': {
        'id': ((data['category'] as Map?)?['id'] ?? 0),
        'name': ((data['category'] as Map?)?['name'] ?? 'Love Match'),
        'description': ((data['category'] as Map?)?['description'] ?? ''),
        'created_at': now,
        'updated_at': now,
      },
      'is_active': data['is_active'] != false,
      'created_at': _iso(data['created_at']).isEmpty
          ? now
          : _iso(data['created_at']),
      'updated_at': _iso(data['updated_at']).isEmpty
          ? now
          : _iso(data['updated_at']),
      'questions': normalizedQuestions,
    });
  }

  static Future<Questionnaire?> _getAdminDefinedQuestionnaire() async {
    final snap = await _questionnaires
        .where('is_active', isEqualTo: true)
        .get();
    if (snap.docs.isEmpty) return null;
    final docs = [...snap.docs];
    docs.sort((a, b) {
      final ad = _toDate(a.data()['updated_at']);
      final bd = _toDate(b.data()['updated_at']);
      return bd.compareTo(ad);
    });
    for (final doc in docs) {
      final q = _questionnaireFromAdminDoc(doc);
      if (q == null) continue;
      final type = q.questionnaireType.toUpperCase();
      if (type == 'LOVE' || type == 'COMPATIBILITY' || type == 'PERSONALITY') {
        return q;
      }
    }
    for (final doc in docs) {
      final q = _questionnaireFromAdminDoc(doc);
      if (q != null) return q;
    }
    return null;
  }

  static Future<Questionnaire> getMatchQuestionnaire(int matchId) async {
    final adminQ = await _getAdminDefinedQuestionnaire();
    if (adminQ != null) {
      return _injectPartnerCustomChoice(matchId, adminQ);
    }

    final snap = await _matchQuestionnaires.doc('default').get();
    if (!snap.exists || snap.data() == null) {
      final q = _buildDefaultMatchQuestionnaire();
      final now = DateTime.now().toIso8601String();
      await _matchQuestionnaires.doc('default').set({
        'id': q.id,
        'title': q.title,
        'description': q.description,
        'questionnaire_type': q.questionnaireType,
        'is_active': true,
        'created_at': now,
        'updated_at': now,
        'questions': (q.questions ?? [])
            .map(
              (e) => {
                'id': e.id,
                'questionnaire': q.id,
                'text': e.text,
                'question_type': e.questionType,
                'order': e.order,
                'is_required': e.isRequired,
                'created_at': now,
                'updated_at': now,
                'choices': (e.choices ?? [])
                    .map(
                      (c) => {
                        'id': c.id,
                        'question': e.id,
                        'text': c.text,
                        'value': c.value,
                        'order': c.order,
                        'is_custom': c.isCustom,
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
      });
      return _injectPartnerCustomChoice(matchId, q);
    }

    final data = snap.data()!;
    final base = Questionnaire.fromJson({
      'id': data['id'] ?? 'default',
      'title': data['title'] ?? 'Questionnaire Love Match',
      'description': data['description'] ?? '',
      'questionnaire_type': data['questionnaire_type'] ?? 'LOVE',
      'category': {
        'id': 0,
        'name': 'Love Match',
        'description': '',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      'is_active': data['is_active'] ?? true,
      'created_at': _iso(data['created_at']).isEmpty
          ? DateTime.now().toIso8601String()
          : _iso(data['created_at']),
      'updated_at': _iso(data['updated_at']).isEmpty
          ? DateTime.now().toIso8601String()
          : _iso(data['updated_at']),
      'questions': (data['questions'] as List? ?? []),
    });
    return _injectPartnerCustomChoice(matchId, base);
  }

  static Future<Questionnaire> _injectPartnerCustomChoice(
    int matchId,
    Questionnaire questionnaire,
  ) async {
    try {
      final me = await _requireAuth();
      final matchSnap = await _matches.doc(matchId.toString()).get();
      if (!matchSnap.exists || matchSnap.data() == null) return questionnaire;

      final matchData = matchSnap.data()!;
      final userUids = (matchData['user_uids'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      final partnerUid = userUids.firstWhere(
        (uid) => uid != me.uid,
        orElse: () => '',
      );
      if (partnerUid.isEmpty) return questionnaire;

      final customTextByQuestion = <String, String>{};

      void mergeCustomFromAnswers(List<Map<String, dynamic>> rawAnswers) {
        for (final a in rawAnswers) {
          final qid = (a['question'] ?? '').toString().trim();
          if (qid.isEmpty) continue;
          final choice = (a['choice'] ?? '').toString().trim();
          final text = (a['answer_text'] ?? '').toString().trim();
          if (text.isEmpty) continue;
          // "Autre" is stored as answer_text with choice = null.
          if (choice.isNotEmpty && choice.toLowerCase() != 'null') continue;
          customTextByQuestion[qid] = text;
        }
      }

      // Priority 1: answers from partner profile form.
      final profileAnswersSnap = await _users
          .doc(partnerUid)
          .collection('profile')
          .doc('answers')
          .get();
      if (profileAnswersSnap.exists && profileAnswersSnap.data() != null) {
        final rawProfileAnswers =
            (profileAnswersSnap.data()!['answers'] as List? ?? [])
                .map((e) => (e as Map).cast<String, dynamic>())
                .toList();
        mergeCustomFromAnswers(rawProfileAnswers);
      }

      // Priority 2 (fallback/extra): answers already submitted in this match.
      final partnerMatchAnswersSnap = await _matches
          .doc(matchId.toString())
          .collection('answers')
          .doc(partnerUid)
          .get();
      if (partnerMatchAnswersSnap.exists &&
          partnerMatchAnswersSnap.data() != null) {
        final rawMatchAnswers =
            (partnerMatchAnswersSnap.data()!['answers'] as List? ?? [])
                .map((e) => (e as Map).cast<String, dynamic>())
                .toList();
        mergeCustomFromAnswers(rawMatchAnswers);
      }

      if (customTextByQuestion.isEmpty) return questionnaire;

      final updatedQuestions = <Question>[];
      for (final q in questionnaire.questions ?? <Question>[]) {
        final customText = customTextByQuestion[q.id];
        if (customText == null || customText.isEmpty) {
          updatedQuestions.add(q);
          continue;
        }

        final existingChoices = List<Choice>.from(q.choices ?? <Choice>[]);
        final alreadyExists = existingChoices.any(
          (c) => c.text.trim().toLowerCase() == customText.toLowerCase(),
        );
        if (alreadyExists) {
          updatedQuestions.add(q);
          continue;
        }

        // Keep only one dynamic "other" option, then append the partner one as 5th.
        final cleanedChoices = existingChoices
            .where((c) => !c.isCustom)
            .toList();
        cleanedChoices.add(
          Choice(
            id: '${q.id}_custom_partner',
            questionId: q.id,
            text: customText,
            value: 1,
            order: 5,
            isCustom: true,
          ),
        );

        updatedQuestions.add(
          Question(
            id: q.id,
            questionnaireId: q.questionnaireId,
            text: q.text,
            questionType: q.questionType,
            order: q.order,
            isRequired: q.isRequired,
            createdAt: q.createdAt,
            updatedAt: q.updatedAt,
            choices: cleanedChoices,
          ),
        );
      }

      return Questionnaire(
        id: questionnaire.id,
        title: questionnaire.title,
        description: questionnaire.description,
        questionnaireType: questionnaire.questionnaireType,
        category: questionnaire.category,
        createdBy: questionnaire.createdBy,
        isActive: questionnaire.isActive,
        createdAt: questionnaire.createdAt,
        updatedAt: questionnaire.updatedAt,
        questions: updatedQuestions,
        categoryName: questionnaire.categoryName,
      );
    } catch (_) {
      return questionnaire;
    }
  }

  static Future<Questionnaire> getProfileQuestionnaire() async {
    final adminQ = await _getAdminDefinedQuestionnaire();
    if (adminQ != null) return adminQ;

    final snap = await _profileQuestionnaires.doc('default').get();
    if (!snap.exists || snap.data() == null) {
      final q = _buildDefaultProfileQuestionnaire();
      final now = DateTime.now().toIso8601String();
      await _profileQuestionnaires.doc('default').set({
        'id': q.id,
        'title': q.title,
        'description': q.description,
        'questionnaire_type': q.questionnaireType,
        'is_active': true,
        'created_at': now,
        'updated_at': now,
        'questions': (q.questions ?? [])
            .map(
              (e) => {
                'id': e.id,
                'questionnaire': q.id,
                'text': e.text,
                'question_type': e.questionType,
                'order': e.order,
                'is_required': e.isRequired,
                'created_at': now,
                'updated_at': now,
                'choices': (e.choices ?? [])
                    .map(
                      (c) => {
                        'id': c.id,
                        'question': e.id,
                        'text': c.text,
                        'value': c.value,
                        'order': c.order,
                        'is_custom': c.isCustom,
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
      });
      return q;
    }

    final data = snap.data()!;
    return Questionnaire.fromJson({
      'id': data['id'] ?? 'profile',
      'title': data['title'] ?? 'Questionnaire personnel',
      'description': data['description'] ?? '',
      'questionnaire_type': data['questionnaire_type'] ?? 'LOVE',
      'category': {
        'id': 1,
        'name': 'Profil',
        'description': '',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      'is_active': data['is_active'] ?? true,
      'created_at': _iso(data['created_at']).isEmpty
          ? DateTime.now().toIso8601String()
          : _iso(data['created_at']),
      'updated_at': _iso(data['updated_at']).isEmpty
          ? DateTime.now().toIso8601String()
          : _iso(data['updated_at']),
      'questions': (data['questions'] as List? ?? []),
    });
  }

  static Future<List<Map<String, dynamic>>> getProfileAnswers() async {
    final me = await _requireAuth();
    final snap = await _users
        .doc(me.uid)
        .collection('profile')
        .doc('answers')
        .get();
    if (snap.exists && snap.data() != null) {
      final data = snap.data()!;
      final list = ((data['answers'] as List?) ?? [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      if (list.isNotEmpty) return list;
    }

    // Fallback: local cache when Firestore is not reachable
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = [
        'profile_answers_${me.uid}',
        'profile_answers_${me.userId}',
      ];
      for (final key in keys) {
        final cached = prefs.getString(key);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is List) {
            return decoded
                .map((e) => (e as Map).cast<String, dynamic>())
                .toList();
          }
        }
      }
    } catch (_) {}

    return [];
  }

  /// Génère un texte de personnalité à partir des réponses du questionnaire
  /// Reformule les questions avant les réponses pour plus de lisibilité
  static String _generatePersonalityText(List<Map<String, dynamic>> answers) {
    if (answers.isEmpty) return '';

    final parts = <String>[];
    for (final answer in answers) {
      // Priorité à answer_text qui contient le texte lisible (nom du choix ou réponse texte)
      // choice contient l'ID du choix mais n'est plus utilisé pour l'affichage
      final questionId = (answer['question'] ?? '').toString().trim();
      final answerText = answer['answer_text']?.toString().trim() ?? '';
      final choice = answer['choice']?.toString().trim() ?? '';

      // Utiliser answer_text en priorité car il contient le texte lisible
      String text = answerText.isNotEmpty ? answerText : choice;
      if (text.isNotEmpty) {
        // Si on a l'ID de la question, on peut l'utiliser comme référence
        // Sinon on affiche juste la réponse
        if (questionId.isNotEmpty) {
          parts.add('Question $questionId: $text');
        } else {
          parts.add(text);
        }
      }
    }

    return parts.join('\n\n');
  }

  /// Génère un texte de personnalité avec résolution des choix via le questionnaire
  /// Cette méthode est plus fiable car elle peut résoudre le texte des choix depuis le questionnaire
  /// Reformule les questions avant les réponses pour plus de lisibilité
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

  static Future<void> submitProfileAnswers(
    String questionnaireId,
    List<Map<String, dynamic>> answers,
  ) async {
    final me = await _requireAuth();
    final profileRef = _users.doc(me.uid).collection('profile').doc('answers');
    final existingSnap = await profileRef.get();
    final existing = ((existingSnap.data()?['answers'] as List?) ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();

    // Merge by question id so autosave of one question does not erase others.
    final mergedByQuestion = <String, Map<String, dynamic>>{
      for (final a in existing)
        (a['question'] ?? '').toString(): {
          'question': (a['question'] ?? '').toString(),
          'choice': a['choice'],
          'answer_text': (a['answer_text'] ?? '').toString(),
        },
    };

    for (final a in answers) {
      final qid = (a['question'] ?? '').toString();
      if (qid.isEmpty) continue;
      mergedByQuestion[qid] = {
        'question': qid,
        'choice': a['choice'],
        'answer_text': (a['answer_text'] ?? '').toString(),
      };
    }

    await profileRef.set({
      'questionnaire': questionnaireId,
      'answers': mergedByQuestion.values.toList(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Récupérer le questionnaire pour résoudre les textes des choix
    Questionnaire questionnaire;
    try {
      questionnaire = await getProfileQuestionnaire();
    } catch (_) {
      questionnaire = _buildDefaultProfileQuestionnaire();
    }

    // Générer le texte de personnalité à partir des réponses et le sauvegarder dans le profil
    final personalityText = _generatePersonalityTextWithQuestionnaire(
      mergedByQuestion.values.toList(),
      questionnaire,
    );

    await _users.doc(me.uid).set({
      'profile_completed': true,
      'interest':
          personalityText, // Sauvegarder le texte de personnalité pour que les autres utilisateurs puissent le voir
      'personality_text': personalityText,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Local cache for fast reads on profile summary
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode(mergedByQuestion.values.toList());
      await prefs.setString('profile_answers_${me.uid}', payload);
      await prefs.setString('profile_answers_${me.userId}', payload);
      await prefs.setBool('profile_answers_saved_${me.uid}', true);
      await prefs.setBool('profile_answers_saved_${me.userId}', true);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> submitMatchAnswers({
    required int matchId,
    required String questionnaireId,
    required List<Map<String, dynamic>> answers,
  }) async {
    final me = await _requireAuth();
    final matchRef = _matches.doc(matchId.toString());
    final matchSnap = await matchRef.get();
    if (!matchSnap.exists) throw Exception('Match introuvable');

    final answersRef = matchRef.collection('answers').doc(me.uid);
    await answersRef.set({
      'uid': me.uid,
      'user_id': me.userId,
      'questionnaire': questionnaireId,
      'answers': answers,
      'submitted_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final matchData = matchSnap.data() ?? <String, dynamic>{};
    final completedBy = (matchData['completed_by'] as List? ?? [])
        .map((e) => e.toString())
        .toSet();
    completedBy.add(me.uid);

    await matchRef.set({
      'completed_by': completedBy.toList(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final userUids = (matchData['user_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    final partnerUid = userUids.firstWhere(
      (uid) => uid != me.uid,
      orElse: () => '',
    );

    double? scoreUser;
    final myAnswers = answers;
    if (partnerUid.isNotEmpty) {
      final partnerProfileSnap = await _users
          .doc(partnerUid)
          .collection('profile')
          .doc('answers')
          .get();

      final partnerAnswers =
          ((partnerProfileSnap.data()?['answers'] as List?) ?? [])
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList();

      String normChoice(dynamic raw) {
        if (raw == null) return '';
        final value = raw.toString().trim().toLowerCase();
        if (value.isEmpty || value == 'null') return '';
        return value;
      }

      String normText(dynamic raw) {
        final value = (raw ?? '').toString().trim().toLowerCase();
        return value;
      }

      final partnerByQuestion = <String, Map<String, dynamic>>{
        for (final a in partnerAnswers)
          (a['question'] ?? '').toString().trim(): a,
      };

      var totalComparable = 0;
      var totalMatch = 0;
      for (final guess in myAnswers) {
        final questionId = (guess['question'] ?? '').toString().trim();
        if (questionId.isEmpty) continue;

        final partnerTruth = partnerByQuestion[questionId];
        if (partnerTruth == null) continue;

        final truthChoice = normChoice(partnerTruth['choice']);
        final truthText = normText(partnerTruth['answer_text']);
        if (truthChoice.isEmpty && truthText.isEmpty) continue;

        totalComparable++;

        final guessedChoice = normChoice(guess['choice']);
        final guessedText = normText(guess['answer_text']);
        final isExactMatch =
            (truthChoice.isNotEmpty && guessedChoice == truthChoice) ||
            (truthText.isNotEmpty && guessedText == truthText);

        if (isExactMatch) {
          totalMatch++;
        }
      }

      if (totalComparable > 0) {
        scoreUser = ((totalMatch * 1000) / totalComparable).round() / 10.0;
      }
    }

    final scoresByUid = <String, dynamic>{
      ...(matchSnap.data()?['scores_by_uid'] as Map<String, dynamic>? ?? {}),
      me.uid: scoreUser,
    };

    double? scoreGlobal;
    final validScores = scoresByUid.values
        .whereType<num>()
        .map((e) => e.toDouble())
        .toList();
    if (validScores.isNotEmpty) {
      final sum = validScores.reduce((a, b) => a + b);
      scoreGlobal = ((sum / validScores.length) * 10).round() / 10.0;
    }

    final bothCompleted =
        partnerUid.isNotEmpty && completedBy.contains(partnerUid);

    final updatePayload = <String, dynamic>{
      'scores_by_uid': scoresByUid,
      'score_global': scoreGlobal,
      'updated_at': FieldValue.serverTimestamp(),
    };
    if (bothCompleted) {
      updatePayload['status'] = 'scored';
    }
    await matchRef.set(updatePayload, SetOptions(merge: true));

    if (bothCompleted) {
      var shouldNotify = false;
      await _db.runTransaction((tx) async {
        final fresh = await tx.get(matchRef);
        final freshData = fresh.data() ?? <String, dynamic>{};
        if (freshData['result_notified'] == true) return;
        shouldNotify = true;
        tx.set(matchRef, {
          'result_notified': true,
          'result_notified_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (shouldNotify) {
        final meData = await _userByUid(me.uid);
        final partnerData = await _userByUid(partnerUid);
        final meName = (meData['first_name'] ?? '').toString().trim();
        final partnerName = (partnerData['first_name'] ?? '').toString().trim();
        final meId = _asInt(meData['id']);
        final partnerId = _asInt(partnerData['id']);

        await _addNotification(
          targetUid: me.uid,
          title: 'Resultat Love Match',
          message:
              'Votre score avec ${partnerName.isEmpty ? 'votre partenaire' : partnerName} est disponible.',
          type: 'match_scored',
          data: {
            'event': 'match_scored',
            'match_id': matchId,
            'partner_id': partnerId,
          },
        );
        await _addNotification(
          targetUid: partnerUid,
          title: 'Resultat Love Match',
          message:
              'Votre score avec ${meName.isEmpty ? 'votre partenaire' : meName} est disponible.',
          type: 'match_scored',
          data: {
            'event': 'match_scored',
            'match_id': matchId,
            'partner_id': meId,
          },
        );
      }
    }

    return {
      'match_id': matchId,
      'score_user': scoreUser,
      'score_global': scoreGlobal,
    };
  }

  static Future<void> scheduleMatch({
    required int matchId,
    required DateTime scheduledAt,
  }) async {
    final me = await _requireAuth();
    final ref = _matches.doc(matchId.toString());
    final snap = await ref.get();
    if (!snap.exists) throw Exception('Match introuvable');
    await ref.set({
      'status': 'scheduled',
      'scheduled_by_uid': {me.uid: scheduledAt.toIso8601String()},
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<List<AppNotification>> getNotifications() async {
    final me = await _requireAuth();
    final q = await _users.doc(me.uid).collection('notifications').get();
    final list = q.docs.map((d) {
      final data = d.data();
      // Apply encoding fix to notification title and message
      final fixedTitle = EncodingHelper.fixEncoding(data['title'] ?? '');
      final fixedMessage = EncodingHelper.fixEncoding(data['message'] ?? '');
      return AppNotification.fromJson({
        'id': _asInt(data['id']),
        'title': fixedTitle,
        'message': fixedMessage,
        'type': data['type'] ?? '',
        'is_read': data['is_read'] == true,
        'data': (data['data'] as Map?)?.cast<String, dynamic>(),
        'created_at': _iso(data['created_at']),
      });
    }).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  static Future<void> notificationRead(int notificationId) async {
    final me = await _requireAuth();
    await _users
        .doc(me.uid)
        .collection('notifications')
        .doc(notificationId.toString())
        .set({
          'is_read': true,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  static Future<void> markMatchResultSeen(int matchId) async {
    final me = await _requireAuth();
    await _matches.doc(matchId.toString()).set({
      'result_seen_by': FieldValue.arrayUnion([me.uid]),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<List<MatchScore>> getMatches() async {
    final me = await _requireAuth();
    final q = await _matches.where('user_uids', arrayContains: me.uid).get();
    final out = <MatchScore>[];
    for (final doc in q.docs) {
      final data = doc.data();
      final uids = (data['user_uids'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      if (uids.length < 2) continue;
      final partnerUid = uids.firstWhere((u) => u != me.uid, orElse: () => '');
      if (partnerUid.isEmpty) continue;
      
      Map<String, dynamic> partnerData;
      try {
        partnerData = await _userByUid(partnerUid);
      } catch (e) {
        debugPrint('[getMatches] Partenaire supprimé ou introuvable: $partnerUid');
        continue;
      }
      
      final partnerSummary = UserSummary.fromJson(
        _userSummary(partnerData, partnerUid),
      );
      final scoresByUid =
          (data['scores_by_uid'] as Map?)?.cast<String, dynamic>() ?? {};
      final completedBy = (data['completed_by'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      final resultSeenBy = (data['result_seen_by'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      final scheduledByUid =
          (data['scheduled_by_uid'] as Map?)?.cast<String, dynamic>() ?? {};
      out.add(
        MatchScore.fromJson({
          'id': _asInt(data['id']),
          'partner': {
            'id': partnerSummary.id,
            'uid': partnerUid, // Inclure le UID Firebase
            'email': partnerSummary.email,
            'first_name': partnerSummary.firstName,
            'last_name': partnerSummary.lastName,
            'gender': partnerSummary.gender,
            'profile_image_url': partnerSummary.profileImageUrl,
            'is_online': partnerSummary.isOnline,
            'is_verified': partnerSummary.isVerified,
            'verified': partnerSummary.isVerified,
            'interest': partnerSummary.interest, // Inclure l'intérêt
          },
          'score_a': (data['score_a'] as num?)?.toDouble(),
          'score_b': (data['score_b'] as num?)?.toDouble(),
          'score_global': (data['score_global'] as num?)?.toDouble(),
          'score_for_user': (scoresByUid[me.uid] as num?)?.toDouble(),
          'score_for_partner': (scoresByUid[partnerUid] as num?)?.toDouble(),
          'status': (data['status'] ?? '').toString(),
          'completed_for_user': completedBy.contains(me.uid),
          'completed_for_partner': completedBy.contains(partnerUid),
          'result_seen_for_user': resultSeenBy.contains(me.uid),
          'scheduled_for_user': scheduledByUid[me.uid]?.toString(),
          'partner_uid': partnerUid, // Inclure le partner_uid
        }),
      );
    }
    out.sort((a, b) => b.id.compareTo(a.id));
    return out;
  }

  static Future<List<Friend>> getFriends() async {
    final me = await _requireAuth();
    final matches = await getMatches();
    final byPartnerId = <int, Friend>{};
    for (final m in matches) {
      final partnerId = m.partner.id;
      if (partnerId == 0 || partnerId == me.userId) continue;
      // Le chat n'est autorisé que si les deux utilisateurs ont complété leur questionnaire de match
      final canChat = m.completedForUser && m.completedForPartner;

      // Récupérer l'intérêt du partenaire depuis le match ou depuis Firestore
      String? partnerInterest = m.partner.interest;

      // Si l'intérêt n'est pas disponible depuis le match, essayer de le récupérer depuis Firestore
      if ((partnerInterest == null || partnerInterest.isEmpty) &&
          m.partnerUid != null) {
        try {
          final partnerProfile = await getUserProfileByUid(m.partnerUid!);
          if (partnerProfile != null) {
            final interestKeys = [
              'interest',
              'personality_text',
              'interests',
              'center_of_interest',
              'centre_of_interest',
              'personality',
            ];
            for (final key in interestKeys) {
              if (partnerProfile.containsKey(key)) {
                final value = partnerProfile[key]?.toString().trim();
                if (value != null && value.isNotEmpty) {
                  partnerInterest = value;
                  break;
                }
              }
            }
          }
        } catch (e) {
          debugPrint(
            '[FirestoreSocialService] Erreur récupération intérêt depuis Firestore: $e',
          );
        }
      }

      byPartnerId[partnerId] = Friend.fromJson({
        'id': partnerId,
        'uid': m.partnerUid ?? m.partner.uid, // Inclure le UID Firebase
        'email': m.partner.email,
        'first_name': m.partner.firstName,
        'last_name': m.partner.lastName,
        'gender': m.partner.gender,
        'profile_image_url': m.partner.profileImageUrl,
        'score_global': m.scoreGlobal,
        'is_online': m.partner.isOnline,
        'is_verified': m.partner.isVerified,
        'interest': partnerInterest, // Inclure l'intérêt du partenaire
        // Le chat n'est autorisé que si les deux ont deviné les réponses de l'autre
        'can_chat': canChat,
      });
    }
    final out = byPartnerId.values.toList();
    out.sort((a, b) {
      final an = '${a.firstName} ${a.lastName}'.trim().toLowerCase();
      final bn = '${b.firstName} ${b.lastName}'.trim().toLowerCase();
      return an.compareTo(bn);
    });
    return out;
  }

  static Future<Conversation> createConversation(int partnerId) async {
    final me = await _requireAuth();
    final partner = await _userById(partnerId);
    final partnerUid = (partner['uid'] ?? '').toString();
    if (partnerUid.isEmpty) throw Exception('Partenaire introuvable');

    final pair = _pairKey(me.userId, partnerId);
    final existing = await _conversations
        .where('pair_key', isEqualTo: pair)
        .limit(1)
        .get();
    if (existing.docs.isNotEmpty) {
      final data = existing.docs.first.data();
      return Conversation.fromJson({
        'id': _asInt(data['id']),
        'partner': _userSummary(partner, partnerUid),
        'last_message': data['last_message'],
      });
    }

    final id = await _nextId('conversation');
    final mySummary = _userSummary(me.user, me.uid);
    final partnerSummary = _userSummary(partner, partnerUid);
    await _conversations.doc(id.toString()).set({
      'id': id,
      'pair_key': pair,
      'participant_uids': [me.uid, partnerUid],
      'participant_ids': [me.userId, partnerId],
      'participants': {me.uid: mySummary, partnerUid: partnerSummary},
      'last_message': null,
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });

    return Conversation.fromJson({
      'id': id,
      'partner': partnerSummary,
      'last_message': null,
    });
  }

  static Future<int?> findConversationIdWithPartner(int partnerId) async {
    final me = await _requireAuth();
    final pair = _pairKey(me.userId, partnerId);
    final existing = await _conversations
        .where('pair_key', isEqualTo: pair)
        .limit(1)
        .get();
    if (existing.docs.isEmpty) return null;
    final data = existing.docs.first.data();
    final id = _asInt(data['id']);
    if (id == 0) return null;
    return id;
  }

  static Future<List<ChatMessage>> getMessages(int conversationId) async {
    final me = await _requireAuth();
    final convo = await _conversations.doc(conversationId.toString()).get();
    if (!convo.exists || convo.data() == null)
      throw Exception('Conversation introuvable');
    final participants = (convo.data()!['participant_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    if (!participants.contains(me.uid)) throw Exception('Acces non autorise');

    final snap = await _conversations
        .doc(conversationId.toString())
        .collection('messages')
        .orderBy('created_at')
        .get();
    return snap.docs
        .map((d) => d.data())
        .map(
          (m) {
            // Apply encoding fix to message text
            final fixedText = EncodingHelper.fixEncoding((m['text'] ?? '').toString());
            return ChatMessage.fromJson({
              'id': _asInt(m['id']),
              'sender_id': _asInt(m['sender_id']),
              'text': fixedText,
              'created_at': _iso(m['created_at']),
              'media_url': (m['media_url'] ?? '').toString(),
              'media_type': (m['media_type'] ?? 'text').toString(),
            });
          },
        )
        .toList();
  }

  static Future<void> clearConversation(int conversationId) async {
    final me = await _requireAuth();
    final convoRef = _conversations.doc(conversationId.toString());
    final convo = await convoRef.get();
    if (!convo.exists || convo.data() == null) {
      throw Exception('Conversation introuvable');
    }
    final participants = (convo.data()!['participant_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    if (!participants.contains(me.uid)) {
      throw Exception('Acces non autorise');
    }

    while (true) {
      final chunk = await convoRef.collection('messages').limit(400).get();
      if (chunk.docs.isEmpty) break;
      final batch = _db.batch();
      for (final doc in chunk.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (chunk.docs.length < 400) break;
    }

    await convoRef.set({
      'last_message': null,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<Map<String, int>> deleteChatMessages({
    required int conversationId,
    required List<int> messageIds,
  }) async {
    final me = await _requireAuth();
    final convoRef = _conversations.doc(conversationId.toString());
    final convo = await convoRef.get();
    if (!convo.exists || convo.data() == null) {
      throw Exception('Conversation introuvable');
    }
    final participants = (convo.data()!['participant_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    if (!participants.contains(me.uid)) {
      throw Exception('Acces non autorise');
    }

    final ids = messageIds.where((id) => id > 0).toSet().toList()..sort();
    if (ids.isEmpty) return {'deleted': 0, 'skipped': 0};

    var deleted = 0;
    var skipped = 0;
    WriteBatch batch = _db.batch();
    var ops = 0;

    for (final id in ids) {
      final ref = convoRef.collection('messages').doc(id.toString());
      final snap = await ref.get();
      if (!snap.exists || snap.data() == null) {
        skipped++;
        continue;
      }
      final data = snap.data()!;
      final senderId = _asInt(data['sender_id']);
      if (senderId != me.userId) {
        skipped++;
        continue;
      }
      batch.delete(ref);
      deleted++;
      ops++;
      if (ops >= 400) {
        await batch.commit();
        batch = _db.batch();
        ops = 0;
      }
    }

    if (ops > 0) {
      await batch.commit();
    }

    final latest = await convoRef
        .collection('messages')
        .orderBy('created_at', descending: true)
        .limit(1)
        .get();
    if (latest.docs.isEmpty) {
      await convoRef.set({
        'last_message': null,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else {
      final m = latest.docs.first.data();
      final rawText = (m['text'] ?? '').toString().trim();
      final mediaType = (m['media_type'] ?? 'text').toString().toUpperCase();
      final preview = rawText.isNotEmpty ? rawText : '[$mediaType]';
      await convoRef.set({
        'last_message': {'text': preview, 'created_at': m['created_at']},
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    return {'deleted': deleted, 'skipped': skipped};
  }

  static Future<ChatMessage> sendChatMedia({
    required int conversationId,
    String? text,
    String? mediaPath,
    String mediaType = 'text',
  }) async {
    final me = await _requireAuth();
    final convoRef = _conversations.doc(conversationId.toString());
    final convo = await convoRef.get();
    if (!convo.exists || convo.data() == null)
      throw Exception('Conversation introuvable');
    final participants = (convo.data()!['participant_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    if (!participants.contains(me.uid)) throw Exception('Acces non autorise');

    final messageId = await _nextId('message');
    String mediaUrl = '';
    if (mediaPath != null && mediaPath.isNotEmpty) {
      final split = mediaPath.split(RegExp(r'[\\/]'));
      final fileName = split.isNotEmpty ? split.last : 'media';
      mediaUrl = await _uploadFileWithFallback(
        storagePath: 'chat_media/$conversationId/$messageId-$fileName',
        localFilePath: mediaPath,
      );
    }

    await convoRef.collection('messages').doc(messageId.toString()).set({
      'id': messageId,
      'sender_uid': me.uid,
      'sender_id': me.userId,
      'text': (text ?? '').trim(),
      'media_url': mediaUrl,
      'media_type': mediaType,
      'created_at': FieldValue.serverTimestamp(),
    });
    final unreadUpdates = <String, dynamic>{};
    for (final uid in participants) {
      if (uid == me.uid) {
        unreadUpdates['unread_count_by.$uid'] = 0;
      } else {
        unreadUpdates['unread_count_by.$uid'] = FieldValue.increment(1);
      }
    }
    await convoRef.set({
      'last_message': {
        'text': (text ?? '').trim().isNotEmpty
            ? text!.trim()
            : '[${mediaType.toUpperCase()}]',
        'created_at': FieldValue.serverTimestamp(),
      },
      'last_message_id': messageId,
      'updated_at': FieldValue.serverTimestamp(),
      ...unreadUpdates,
    }, SetOptions(merge: true));

    return ChatMessage.fromJson({
      'id': messageId,
      'sender_id': me.userId,
      'text': (text ?? '').trim(),
      'created_at': DateTime.now().toIso8601String(),
      'media_url': mediaUrl,
      'media_type': mediaType,
    });
  }

  static Future<void> markConversationRead({
    required int conversationId,
    int? lastMessageId,
  }) async {
    final me = await _requireAuth();
    final convoRef = _conversations.doc(conversationId.toString());
    final convo = await convoRef.get();
    if (!convo.exists || convo.data() == null) {
      throw Exception('Conversation introuvable');
    }
    final participants = (convo.data()!['participant_uids'] as List? ?? [])
        .map((e) => e.toString())
        .toList();
    if (!participants.contains(me.uid)) {
      throw Exception('Acces non autorise');
    }
    final updates = <String, dynamic>{
      'unread_count_by.${me.uid}': 0,
      'last_read_by.${me.uid}': FieldValue.serverTimestamp(),
    };
    if (lastMessageId != null && lastMessageId > 0) {
      updates['last_read_message_id_by.${me.uid}'] = lastMessageId;
    }
    await convoRef.set(updates, SetOptions(merge: true));
  }

  static Stream<int> watchUnreadMessagesCount() async* {
    _AuthContext auth;
    try {
      auth = await _requireAuth();
    } catch (_) {
      yield 0;
      return;
    }
    final uid = auth.uid;
    yield* _conversations
        .where('participant_uids', arrayContains: uid)
        .snapshots()
        .map((snap) {
          var total = 0;
          for (final doc in snap.docs) {
            final data = doc.data();
            final counts = (data['unread_count_by'] as Map? ?? {});
            total += _asInt(counts[uid]);
          }
          return total;
        });
  }

  static Stream<Map<int, int>> watchUnreadMessagesByPartner() async* {
    _AuthContext auth;
    try {
      auth = await _requireAuth();
    } catch (_) {
      yield <int, int>{};
      return;
    }
    final uid = auth.uid;
    final meId = auth.userId;
    debugPrint(
      '[FIRESTORE] watchUnreadMessagesByPartner: uid=$uid, meId=$meId',
    );
    yield* _conversations.where('participant_uids', arrayContains: uid).snapshots().map((
      snap,
    ) {
      final result = <int, int>{};
      debugPrint(
        '[FIRESTORE] watchUnreadMessagesByPartner: ${snap.docs.length} conversations',
      );
      for (final doc in snap.docs) {
        final data = doc.data();
        debugPrint(
          '[FIRESTORE] Convo ${doc.id}: data keys = ${data.keys.toList()}',
        );
        // Firestore stocke les champs imbriqués avec des points, donc on utilise la clé complète
        final unreadCount = _asInt(data['unread_count_by.$uid']);
        debugPrint(
          '[FIRESTORE] Convo ${doc.id}: unreadCount from unread_count_by.$uid = $unreadCount',
        );

        final ids = (data['participant_ids'] as List? ?? [])
            .map((e) => _asInt(e))
            .toList();
        final partnerId = ids.firstWhere((id) => id != meId, orElse: () => 0);
        if (partnerId == 0) continue;
        debugPrint(
          '[FIRESTORE] Convo ${doc.id}: partnerId=$partnerId, count=$unreadCount (for uid=$uid)',
        );
        if (unreadCount > 0) {
          result[partnerId] = unreadCount;
        }
      }
      debugPrint('[FIRESTORE] watchUnreadMessagesByPartner result: $result');
      return result;
    });
  }

  // Stream pour écouter les nouveaux messages en temps réel
  static Stream<List<Map<String, dynamic>>> watchNewMessages() async* {
    debugPrint('[FIRESTORE] watchNewMessages() appelé');
    _AuthContext auth;
    try {
      auth = await _requireAuth();
      debugPrint(
        '[FIRESTORE] Auth réussi, uid: ${auth.uid}, userId: ${auth.userId}',
      );
    } catch (e) {
      debugPrint('[FIRESTORE] Erreur auth: $e');
      yield [];
      return;
    }
    final uid = auth.uid;

    debugPrint('[FIRESTORE] Début du stream pour uid: $uid');

    yield* _conversations.where('participant_uids', arrayContains: uid).snapshots().asyncMap((
      snap,
    ) async {
      debugPrint(
        '[FIRESTORE] Snapshot reçu, nombre de documents: ${snap.docs.length}',
      );
      final newMessages = <Map<String, dynamic>>[];

      for (final doc in snap.docs) {
        final data = doc.data();
        debugPrint('[FIRESTORE] Document: ${doc.id}');
        debugPrint('[FIRESTORE] Document data keys: ${data.keys.toList()}');

        final lastMessage = data['last_message'] as Map<String, dynamic>?;

        if (lastMessage != null) {
          // Firestore stocke les champs imbriqués avec des points, donc on utilise la clé complète
          final unreadCount = _asInt(data['unread_count_by.$uid']);
          debugPrint(
            '[FIRESTORE] Conversation ${doc.id}: unreadCount=$unreadCount (from unread_count_by.$uid)',
          );

          if (unreadCount > 0) {
            // Obtenir les détails du partenaire (pas de l'utilisateur actuel)
            final participants =
                (data['participants'] as Map<String, dynamic>? ?? {});
            String partnerName = 'Quelqu\'un';

            // Trouver le partenaire qui n'est pas l'utilisateur actuel
            for (final entry in participants.entries) {
              if (entry.key != uid && entry.value is Map) {
                final partnerData = entry.value as Map<String, dynamic>;
                partnerName =
                    '${partnerData['first_name'] ?? ''} ${partnerData['last_name'] ?? ''}'
                        .trim();
                if (partnerName.isEmpty) partnerName = 'Quelqu\'un';
                break;
              }
            }

            // Obtenir l'ID du partenaire
            final participantIds = (data['participant_ids'] as List? ?? [])
                .map((e) => _asInt(e))
                .toList();
            final partnerId = participantIds.firstWhere(
              (id) => id != auth.userId,
              orElse: () => 0,
            );

            newMessages.add({
              'partner_id': partnerId,
              'partner_name': partnerName,
              'last_message': lastMessage['text'] ?? '',
              'unread_count': unreadCount,
              'conversation_id': _asInt(data['id']),
            });
            debugPrint(
              '[FIRESTORE] Message ajouté: partnerName=$partnerName, unreadCount=$unreadCount',
            );
          }
        }
      }
      debugPrint(
        '[FIRESTORE] Total messages à retourner: ${newMessages.length}',
      );
      return newMessages;
    });
  }

  // Méthode pour obtenir les conversations avec des messages non lus
  static Future<List<Map<String, dynamic>>>
  getChatConversationsWithUnread() async {
    final auth = await _requireAuth();
    final uid = auth.uid;
    final meId = auth.userId;

    final snap = await _conversations
        .where('participant_uids', arrayContains: uid)
        .get();

    final result = <Map<String, dynamic>>[];

    for (final doc in snap.docs) {
      final data = doc.data();
      // Firestore stocke les champs imbriqués avec des points, donc on utilise la clé complète
      final unreadCount = _asInt(data['unread_count_by.$uid']);

      if (unreadCount > 0) {
        // Obtenir les détails du partenaire
        final participants =
            (data['participants'] as Map<String, dynamic>? ?? {});
        String partnerName = 'Quelqu\'un';

        for (final entry in participants.entries) {
          if (entry.key != uid && entry.value is Map) {
            final partnerData = entry.value as Map<String, dynamic>;
            partnerName =
                '${partnerData['first_name'] ?? ''} ${partnerData['last_name'] ?? ''}'
                    .trim();
            if (partnerName.isEmpty) partnerName = 'Quelqu\'un';
            break;
          }
        }

        // Obtenir l'ID du partenaire
        final participantIds = (data['participant_ids'] as List? ?? [])
            .map((e) => _asInt(e))
            .toList();
        final partnerId = participantIds.firstWhere(
          (id) => id != meId,
          orElse: () => 0,
        );

        final lastMessage = data['last_message'] as Map<String, dynamic>?;

        result.add({
          'partner_id': partnerId,
          'partner_name': partnerName,
          'last_message': lastMessage?['text'] ?? '',
          'unread_count': unreadCount,
          'conversation_id': _asInt(data['id']),
        });
      }
    }

    return result;
  }

  // Méthode pour obtenir les messages non lus par partenaire (pour l'API)
  static Future<Map<int, int>> getUnreadMessagesByPartnerFromApi() async {
    return getChatConversationsWithUnread().then((list) {
      final result = <int, int>{};
      for (final item in list) {
        final partnerId = item['partner_id'] as int;
        final unreadCount = item['unread_count'] as int;
        if (partnerId > 0 && unreadCount > 0) {
          result[partnerId] = unreadCount;
        }
      }
      return result;
    });
  }

  static Future<List<PostItem>> getPosts({int? userId}) async {
    final me = await _requireAuth();
    Query<Map<String, dynamic>> query = _posts;
    if (userId != null) {
      query = query.where('user_id', isEqualTo: userId);
    }
    final snap = await query.get();
    final posts = <PostItem>[];
    for (final d in snap.docs) {
      final p = d.data();
      final postId = _asInt(p['id']);
      final likeDoc = await _posts
          .doc(postId.toString())
          .collection('likes')
          .doc(me.uid)
          .get();
      final userJson =
          (p['user'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
      posts.add(
        PostItem.fromJson({
          'id': postId,
          'user': userJson,
          'caption': (p['caption'] ?? '').toString(),
          'media_url': (p['media_url'] ?? '').toString(),
          'media_type': (p['media_type'] ?? 'image').toString(),
          'likes_count': _asInt(p['likes_count']),
          'comments_count': _asInt(p['comments_count']),
          'liked': likeDoc.exists,
          'created_at': _iso(p['created_at']),
        }),
      );
    }
    posts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return posts;
  }

  static Future<PostItem> createPost({
    required String filePath,
    required String mediaType,
    String caption = '',
  }) async {
    final me = await _requireAuthForWrite();
    final postId = await _nextId('post');
    final split = filePath.split(RegExp(r'[\\/]'));
    final fileName = split.isNotEmpty ? split.last : 'media';
    final mediaUrl = await _uploadFileWithFallback(
      storagePath: 'posts/${me.uid}/$postId-$fileName',
      localFilePath: filePath,
    );
    final user = _userSummary(me.user, me.uid);

    await _posts.doc(postId.toString()).set({
      'id': postId,
      'user_uid': me.uid,
      'user_id': me.userId,
      'user': user,
      'caption': caption,
      'media_url': mediaUrl,
      'media_type': mediaType,
      'likes_count': 0,
      'comments_count': 0,
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });

    return PostItem.fromJson({
      'id': postId,
      'user': user,
      'caption': caption,
      'media_url': mediaUrl,
      'media_type': mediaType,
      'likes_count': 0,
      'comments_count': 0,
      'liked': false,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  static Future<PostItem> updatePost({
    required int postId,
    String? caption,
  }) async {
    final me = await _requireAuth();
    final ref = _posts.doc(postId.toString());
    final snap = await ref.get();
    if (!snap.exists || snap.data() == null)
      throw Exception('Publication introuvable');
    final data = snap.data()!;
    if ((data['user_uid'] ?? '') != me.uid) {
      throw Exception('Action non autorisee');
    }

    await ref.set({
      if (caption != null) 'caption': caption,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final fresh = await ref.get();
    final d = fresh.data()!;
    final likeDoc = await ref.collection('likes').doc(me.uid).get();
    return PostItem.fromJson({
      'id': _asInt(d['id']),
      'user': (d['user'] as Map?)?.cast<String, dynamic>() ?? {},
      'caption': (d['caption'] ?? '').toString(),
      'media_url': (d['media_url'] ?? '').toString(),
      'media_type': (d['media_type'] ?? 'image').toString(),
      'likes_count': _asInt(d['likes_count']),
      'comments_count': _asInt(d['comments_count']),
      'liked': likeDoc.exists,
      'created_at': _iso(d['created_at']),
    });
  }

  static Future<void> deletePost(int postId) async {
    final me = await _requireAuth();
    final ref = _posts.doc(postId.toString());
    final snap = await ref.get();
    if (!snap.exists || snap.data() == null)
      throw Exception('Publication introuvable');
    final data = snap.data()!;
    if ((data['user_uid'] ?? '') != me.uid) {
      throw Exception('Action non autorisee');
    }
    await ref.delete();
  }

  static Future<bool> toggleLike(int postId) async {
    final me = await _requireAuth();
    final postRef = _posts.doc(postId.toString());
    final likeRef = postRef.collection('likes').doc(me.uid);
    return _db.runTransaction((tx) async {
      final postSnap = await tx.get(postRef);
      if (!postSnap.exists || postSnap.data() == null) {
        throw Exception('Publication introuvable');
      }
      final likeSnap = await tx.get(likeRef);
      final currentLikes = _asInt(postSnap.data()!['likes_count']);
      if (likeSnap.exists) {
        tx.delete(likeRef);
        tx.set(postRef, {
          'likes_count': currentLikes > 0 ? currentLikes - 1 : 0,
        }, SetOptions(merge: true));
        return false;
      }
      tx.set(likeRef, {
        'uid': me.uid,
        'user_id': me.userId,
        'user': _userSummary(me.user, me.uid),
        'created_at': FieldValue.serverTimestamp(),
      });
      tx.set(postRef, {
        'likes_count': currentLikes + 1,
      }, SetOptions(merge: true));
      return true;
    });
  }

  static Future<List<PostComment>> getComments(int postId) async {
    await _requireAuth();
    final q = await _posts
        .doc(postId.toString())
        .collection('comments')
        .orderBy('created_at')
        .get();
    return q.docs.map((d) {
      final c = d.data();
      return PostComment.fromJson({
        'id': _asInt(c['id']),
        'uid': c['uid']?.toString(),
        'user_id': _asInt(c['user_id']),
        'user': (c['user'] as Map?)?.cast<String, dynamic>() ?? {},
        'text': (c['text'] ?? '').toString(),
        'created_at': _iso(c['created_at']),
      });
    }).toList();
  }

  static Future<List<UserSummary>> getPostLikes(int postId) async {
    await _requireAuth();
    final q = await _posts.doc(postId.toString()).collection('likes').get();
    return q.docs
        .map(
          (d) =>
              (d.data()['user'] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{},
        )
        .map(UserSummary.fromJson)
        .toList();
  }

  static Future<PostComment> addComment(int postId, String text) async {
    final me = await _requireAuth();
    final commentId = await _nextId('comment');
    final postRef = _posts.doc(postId.toString());
    final ref = postRef.collection('comments').doc(commentId.toString());
    await ref.set({
      'id': commentId,
      'uid': me.uid,
      'user_id': me.userId,
      'user': _userSummary(me.user, me.uid),
      'text': text,
      'created_at': FieldValue.serverTimestamp(),
    });
    await postRef.set({
      'comments_count': FieldValue.increment(1),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return PostComment.fromJson({
      'id': commentId,
      'uid': me.uid,
      'user_id': me.userId,
      'user': _userSummary(me.user, me.uid),
      'text': text,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  static Future<void> updateComment({
    required int postId,
    required int commentId,
    required String text,
  }) async {
    final me = await _requireAuth();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw Exception('Le commentaire ne peut pas etre vide.');
    }

    final commentRef = _posts
        .doc(postId.toString())
        .collection('comments')
        .doc(commentId.toString());
    final snap = await commentRef.get();
    final data = snap.data();
    if (!snap.exists || data == null) {
      throw Exception('Commentaire introuvable.');
    }
    final ownerUid = data['uid']?.toString();
    if (ownerUid != null && ownerUid.isNotEmpty && ownerUid != me.uid) {
      throw Exception('Vous ne pouvez modifier que vos commentaires.');
    }

    await commentRef.set({
      'text': trimmed,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<void> deleteComment({
    required int postId,
    required int commentId,
  }) async {
    final me = await _requireAuth();
    final postRef = _posts.doc(postId.toString());
    final commentRef = postRef.collection('comments').doc(commentId.toString());

    await _db.runTransaction((tx) async {
      final commentSnap = await tx.get(commentRef);
      if (!commentSnap.exists || commentSnap.data() == null) {
        return;
      }
      final ownerUid = commentSnap.data()!['uid']?.toString();
      if (ownerUid != null && ownerUid.isNotEmpty && ownerUid != me.uid) {
        throw Exception('Vous ne pouvez supprimer que vos commentaires.');
      }

      final postSnap = await tx.get(postRef);
      final currentComments = _asInt(postSnap.data()?['comments_count']);

      tx.delete(commentRef);
      tx.set(postRef, {
        'comments_count': currentComments > 0 ? currentComments - 1 : 0,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  // ============ STORIES METHODS ============

  /// Get all stories from Firebase
  static Future<List<StoryGroup>> getStories() async {
    try {
      final me = await _requireAuth();
      final now = DateTime.now();
      final expiryThreshold = now.subtract(Duration(hours: 24));

      // Get all stories
      final storiesSnap = await _stories
          .orderBy('created_at', descending: true)
          .get();

      debugPrint('[STORIES] Stories reçues: ${storiesSnap.docs.length} groupes');

      final Map<String, List<Story>> groupedStories = {};

      for (final doc in storiesSnap.docs) {
        final data = doc.data();
        final createdAt = (data['created_at'] as Timestamp?)?.toDate();

        // Skip expired stories
        if (createdAt != null && createdAt.isBefore(expiryThreshold)) {
          continue;
        }

        final userUid = data['uid']?.toString();
        if (userUid == null || userUid.isEmpty) continue;

        // Get user data
        try {
          final userData = await _userByUid(userUid);
          
          // Apply encoding fix to user data
          final fixedUserData = EncodingHelper.fixMapEncoding(userData);

          final story = Story(
            id: doc.id.hashCode,
            userId: _uidToStableInt(userUid),
            user: UserSummary(
              id: _uidToStableInt(userUid),
              email: fixedUserData['email'] ?? '',
              firstName: fixedUserData['first_name'] ?? '',
              lastName: fixedUserData['last_name'] ?? '',
              gender: fixedUserData['gender'],
              profileImageUrl: fixedUserData['profile_image_url'],
              coverImageUrl: null,
            ),
            mediaUrl: data['media_url'] ?? '',
            mediaType: data['media_type'] ?? 'image',
            createdAt: createdAt?.toIso8601String() ?? '',
            isViewed: false,
            viewsCount: _asInt(data['views_count']),
          );

          if (!groupedStories.containsKey(userUid)) {
            groupedStories[userUid] = [];
          }
          groupedStories[userUid]!.add(story);
        } catch (e) {
          debugPrint('[FirestoreSocialService] Error getting user data: $e');
          continue;
        }
      }

      debugPrint('[STORIES] Stories après filtrage: ${groupedStories.length} groupes');

      // Convert to StoryGroup list
      final result = groupedStories.entries.map((entry) {
        final stories = entry.value;
        final hasUnviewed = stories.any((s) => !s.isViewed);
        return StoryGroup(
          user: stories.first.user,
          stories: stories,
          hasUnviewedStories: hasUnviewed,
        );
      }).toList();
      
      debugPrint('[STORIES] Chargement terminé avec succès');
      return result;
    } catch (e) {
      debugPrint('[FirestoreSocialService] Erreur getStories: $e');
      return [];
    }
  }

  /// Create a new story in Firebase
  static Future<Story?> createStory({
    required String filePath,
    required String mediaType,
  }) async {
    try {
      final me = await _requireAuth();

      // Upload media using the fallback system (Cloudinary first, then Firebase)
      final split = filePath.split(RegExp(r'[\\/]'));
      final originalName = split.isNotEmpty ? split.last : 'media';
      final extension = originalName.contains('.')
          ? originalName.split('.').last
          : '';
      final normalizedExt = extension.isNotEmpty
          ? extension
          : (mediaType == 'video' ? 'mp4' : 'jpg');
      final fileName =
          '${me.uid}_${DateTime.now().millisecondsSinceEpoch}.$normalizedExt';
      final mediaUrl = await _uploadFileWithFallback(
        storagePath: 'stories/$fileName',
        localFilePath: filePath,
      );

      // Create story document
      final now = DateTime.now();
      final docRef = _stories.doc();

      await docRef.set({
        'uid': me.uid,
        'user_id': me.userId,
        'media_url': mediaUrl,
        'media_type': mediaType,
        'created_at': Timestamp.fromDate(now),
        'views_count': 0,
        'created_by': me.userId,
      });

      return Story(
        id: docRef.id.hashCode,
        userId: me.userId,
        user: UserSummary(
          id: me.userId,
          email: me.user['email'] ?? '',
          firstName: me.user['first_name'] ?? '',
          lastName: me.user['last_name'] ?? '',
          gender: me.user['gender'],
          profileImageUrl: me.user['profile_image_url'],
          coverImageUrl: null,
        ),
        mediaUrl: mediaUrl,
        mediaType: mediaType,
        createdAt: now.toIso8601String(),
        isViewed: false,
        viewsCount: 0,
      );
    } catch (e) {
      debugPrint('[FirestoreSocialService] Erreur createStory: $e');
      return null;
    }
  }

  /// Mark a story as viewed
  static Future<void> viewStory(int storyId) async {
    try {
      // Implementation depends on how stories are tracked
      debugPrint('[FirestoreSocialService] viewStory called for: $storyId');
    } catch (e) {
      debugPrint('[FirestoreSocialService] Erreur viewStory: $e');
    }
  }

  /// Delete a story
  static Future<void> deleteStory(int storyId) async {
    try {
      // Find and delete the story document
      final storiesSnap = await _stories.get();
      for (final doc in storiesSnap.docs) {
        if (doc.id.hashCode == storyId) {
          // Delete media from storage
          final data = doc.data();
          final mediaUrl = data['media_url']?.toString();
          if (mediaUrl != null && mediaUrl.isNotEmpty) {
            try {
              await _storage.refFromURL(mediaUrl).delete();
            } catch (_) {}
          }
          await doc.reference.delete();
          break;
        }
      }
    } catch (e) {
      debugPrint('[FirestoreSocialService] Erreur deleteStory: $e');
    }
  }

  // ============ PROFILE VERIFICATION ============

  // Upload de la pièce d'identité (recto et verso)
  static Future<Map<String, dynamic>> uploadIdCard({
    required String frontPath,
    required String backPath,
    String? fullName,
  }) async {
    final me = await _requireAuthForWrite();
    final ts = DateTime.now().millisecondsSinceEpoch;

    // Upload recto
    final frontUrl = await _uploadFileWithFallback(
      storagePath: 'verification/${me.uid}/id_card_front_$ts.jpg',
      localFilePath: frontPath,
    );

    // Upload verso
    final backUrl = await _uploadFileWithFallback(
      storagePath: 'verification/${me.uid}/id_card_back_$ts.jpg',
      localFilePath: backPath,
    );

    // Sauvegarder les URLs dans le profil utilisateur
    final normalizedFullName = (fullName ?? '').trim();
    await _users.doc(me.uid).set({
      'id_card_front': frontUrl,
      'id_card_back': backUrl,
      if (normalizedFullName.isNotEmpty)
        'verification_full_name': normalizedFullName,
      'verification_step': 'id_card_submitted',
      'verification_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return {'front_url': frontUrl, 'back_url': backUrl};
  }

  // Upload du selfie pour vérification
  static Future<Map<String, dynamic>> uploadSelfieVerification({
    required String selfiePath,
  }) async {
    final me = await _requireAuthForWrite();
    final ts = DateTime.now().millisecondsSinceEpoch;

    final selfieUrl = await _uploadFileWithFallback(
      storagePath: 'verification/${me.uid}/selfie_verification_$ts.jpg',
      localFilePath: selfiePath,
    );

    // Sauvegarder l'URL du selfie et passer à l'étape suivante
    await _users.doc(me.uid).set({
      'selfie_verification': selfieUrl,
      'verification_step': 'selfie_submitted',
      'verification_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return {'selfie_url': selfieUrl};
  }

  static Future<Map<String, dynamic>> verifyProfileWithMedia({
    required String selfiePath,
    required String livenessPath,
    required List<String> actions,
  }) async {
    final me = await _requireAuthForWrite();
    final ts = DateTime.now().millisecondsSinceEpoch;
    if (!MediaStorageConfig.isCloudinaryEnabled) {
      throw Exception(
        'Cloudinary non configure. Ajoutez CLOUDINARY_CLOUD_NAME et CLOUDINARY_UPLOAD_PRESET.',
      );
    }
    final selfieUrl = await _uploadToCloudinary(
      storagePath: 'verification/${me.uid}/selfie_$ts.jpg',
      localFilePath: selfiePath,
      resourceType: 'image',
    );
    final liveResourceType = _resourceTypeFromPath(livenessPath);
    final liveExtension =
        livenessPath.toLowerCase().endsWith('.jpg') ||
            livenessPath.toLowerCase().endsWith('.jpeg')
        ? 'jpg'
        : (livenessPath.toLowerCase().endsWith('.png')
              ? 'png'
              : (liveResourceType == 'video' ? 'mp4' : 'bin'));
    final liveUrl = await _uploadToCloudinary(
      storagePath: 'verification/${me.uid}/liveness_$ts.$liveExtension',
      localFilePath: livenessPath,
      resourceType: liveResourceType,
    );

    await _users.doc(me.uid).set({
      'is_verified': false,
      'verified': false,
      'verification_status': 'pending',
      'verification_step': 'submitted',
      'verification_selfie': selfieUrl,
      'verification_liveness_video': liveUrl,
      'verification_liveness_type': liveResourceType,
      'verification_images': [selfieUrl, liveUrl],
      'verification_actions': actions,
      'verification_requested_at': FieldValue.serverTimestamp(),
      'verification_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return {
      'selfie_url': selfieUrl,
      'liveness_url': liveUrl,
      'status': 'pending',
    };
  }

  static Stream<List<Map<String, dynamic>>> watchVerificationRequests({
    List<String> statuses = const ['pending'],
  }) {
    final wanted = statuses
        .map((s) => s.toLowerCase().trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    if (wanted.isEmpty) {
      wanted.add('pending');
    }

    return _users.snapshots().map((snap) {
      final list = <Map<String, dynamic>>[];
      for (final doc in snap.docs) {
        final data = doc.data();
        final status = (data['verification_status'] ?? '')
            .toString()
            .toLowerCase();
        if (!wanted.contains(status)) continue;
        list.add({
          'uid': doc.id,
          'id': _asInt(data['id']),
          'first_name': (data['first_name'] ?? '').toString(),
          'last_name': (data['last_name'] ?? '').toString(),
          'email': (data['email'] ?? '').toString(),
          'phone': (data['phone'] ?? '').toString(),
          'profile_image_url':
              (data['profile_image_url'] ?? data['profile_image'])?.toString(),
          'verification_status': status,
          'verification_step': (data['verification_step'] ?? '').toString(),
          'verification_requested_at': data['verification_requested_at'],
          'verification_updated_at': data['verification_updated_at'],
          'verification_reviewed_at': data['verification_reviewed_at'],
          'verification_review_note': (data['verification_review_note'] ?? '')
              .toString(),
          'verification_full_name': (data['verification_full_name'] ?? '')
              .toString(),
          'id_card_front': (data['id_card_front'] ?? '').toString(),
          'id_card_back': (data['id_card_back'] ?? '').toString(),
          'selfie_verification':
              (data['selfie_verification'] ?? data['verification_selfie'] ?? '')
                  .toString(),
          'verification_selfie': (data['verification_selfie'] ?? '').toString(),
          'verification_liveness_video':
              (data['verification_liveness_video'] ?? '').toString(),
          'verification_actions':
              (data['verification_actions'] as List?)
                  ?.map((e) => '$e')
                  .toList() ??
              const <String>[],
          'is_verified':
              data['is_verified'] == true || data['verified'] == true,
        });
      }

      list.sort((a, b) {
        final bTime = _asDateTime(
          b['verification_requested_at'] ?? b['verification_updated_at'],
        );
        final aTime = _asDateTime(
          a['verification_requested_at'] ?? a['verification_updated_at'],
        );
        return bTime.compareTo(aTime);
      });
      return list;
    });
  }

  static Future<void> reviewVerificationRequest({
    required String userUid,
    required bool approve,
    String? reason,
  }) async {
    final me = await _requireAuthForWrite();
    final role = (me.user['role'] ?? '').toString().toLowerCase();
    final email =
        (me.user['email'] ?? FirebaseAuth.instance.currentUser?.email ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final isSuper = me.user['is_super_admin'] == true;
    final isAdminFlag =
        me.user['is_admin'] == true ||
        me.user['admin'] == true ||
        (me.user['profile_mode'] ?? '').toString().toLowerCase() == 'admin';
    final allowedRoles = {'admin', 'superadmin', 'super_admin'};
    if (!allowedRoles.contains(role) &&
        !isSuper &&
        !isAdminFlag &&
        !SuperAdminConfig.isBootstrapEmail(email)) {
      throw Exception('Accès réservé aux administrateurs.');
    }

    final status = approve ? 'approved' : 'rejected';
    await _users.doc(userUid).set({
      'verification_status': status,
      'verification_step': approve ? 'approved' : 'rejected',
      'verification_review_note': (reason ?? '').trim(),
      'verification_reviewed_by_uid': me.uid,
      'verification_reviewed_by': me.userId,
      'verification_reviewed_at': FieldValue.serverTimestamp(),
      'verification_updated_at': FieldValue.serverTimestamp(),
      'is_verified': approve,
      'verified': approve,
    }, SetOptions(merge: true));

    await _addNotification(
      targetUid: userUid,
      title: approve ? 'Verification approuvee' : 'Verification refusee',
      message: approve
          ? 'Votre compte est maintenant verifie. Le badge bleu est actif.'
          : ((reason ?? '').trim().isNotEmpty
                ? 'Verification refusee: ${reason!.trim()}'
                : 'Votre demande de verification a ete refusee.'),
      type: 'verification',
      data: {'status': status},
    );
  }

  // ============ PERSONALITY TEMPLATE METHODS ============

  static Future<Map<String, dynamic>> getPersonalityTemplate() async {
    await _requireAuth();
    final snap = await _personalityTemplates.doc('default').get();
    final data = snap.data() ?? <String, dynamic>{};
    final lines = ((data['lines'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return {
      'id': 'default',
      'title': (data['title'] ?? '').toString(),
      'lines': lines,
      'created_at': _iso(data['created_at']),
      'updated_at': _iso(data['updated_at']),
    };
  }

  static Future<Map<String, dynamic>> savePersonalityTemplate({
    required List<String> lines,
    String title = '',
  }) async {
    final me = await _requireAuthForWrite();
    final cleanedLines = lines
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final ref = _personalityTemplates.doc('default');
    final existing = await ref.get();

    await ref.set({
      'title': title.trim(),
      'lines': cleanedLines,
      'updated_at': FieldValue.serverTimestamp(),
      'updated_by': me.userId,
      'updated_by_uid': me.uid,
      if (!existing.exists) 'created_at': FieldValue.serverTimestamp(),
      if (!existing.exists) 'created_by': me.userId,
      if (!existing.exists) 'created_by_uid': me.uid,
    }, SetOptions(merge: true));

    return {
      'id': 'default',
      'title': title.trim(),
      'lines': cleanedLines,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  // ============ ADMIN INFOS METHODS ============

  static Future<List<AdminInfo>> getAdminInfos() async {
    try {
      await _requireAuth();
      final snap = await _adminInfos
          .orderBy('updated_at', descending: true)
          .get();
      return snap.docs.map((d) {
        final data = d.data();
        return AdminInfo.fromJson({
          'id': d.id,
          'title': data['title'],
          'content': data['content'],
          'created_at': _iso(data['created_at']),
          'updated_at': _iso(data['updated_at']),
          'duration_hours': data['duration_hours'],
          'expires_at': _iso(data['expires_at']),
        });
      }).toList();
    } catch (e) {
      debugPrint('[FirestoreSocialService] Erreur getAdminInfos: $e');
      return [];
    }
  }

  static Future<AdminInfo> createAdminInfo({
    required String title,
    required String content,
    required int durationHours,
  }) async {
    final me = await _requireAuthForWrite();
    final safeDuration = durationHours <= 0 ? 24 : durationHours;
    final now = DateTime.now();
    final expiresAt = now.add(Duration(hours: safeDuration));
    final ref = _adminInfos.doc();
    await ref.set({
      'title': title,
      'content': content,
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
      'duration_hours': safeDuration,
      'expires_at': Timestamp.fromDate(expiresAt),
      'created_by': me.userId,
      'created_by_uid': me.uid,
    });
    return AdminInfo(
      id: ref.id,
      title: title,
      content: content,
      createdAt: now.toIso8601String(),
      updatedAt: now.toIso8601String(),
      durationHours: safeDuration,
      expiresAt: expiresAt.toIso8601String(),
    );
  }

  static Future<AdminInfo> updateAdminInfo({
    required String id,
    required String title,
    required String content,
    required int durationHours,
  }) async {
    await _requireAuthForWrite();
    final ref = _adminInfos.doc(id);
    final safeDuration = durationHours <= 0 ? 24 : durationHours;
    final now = DateTime.now();
    final expiresAt = now.add(Duration(hours: safeDuration));
    await ref.set({
      'title': title,
      'content': content,
      'updated_at': FieldValue.serverTimestamp(),
      'duration_hours': safeDuration,
      'expires_at': Timestamp.fromDate(expiresAt),
    }, SetOptions(merge: true));
    return AdminInfo(
      id: id,
      title: title,
      content: content,
      createdAt: '',
      updatedAt: now.toIso8601String(),
      durationHours: safeDuration,
      expiresAt: expiresAt.toIso8601String(),
    );
  }

  static Future<void> deleteAdminInfo(String id) async {
    await _requireAuthForWrite();
    await _adminInfos.doc(id).delete();
  }

  static Future<void> deleteUserData(String uid) async {
    await _users.doc(uid).delete();
  }
}
