import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/super_admin.dart';
import '../utils/encoding_helper.dart';
import 'theme_service.dart' as ts;
import 'firebase_service.dart';
import 'firestore_social_service.dart';
import 'session_service.dart';

class ApiService {
  static dynamic _toJsonSafe(dynamic value) {
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is DateTime) {
      return value.toIso8601String();
    }
    if (value is Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), _toJsonSafe(val)),
      );
    }
    if (value is Iterable) {
      return value.map(_toJsonSafe).toList();
    }
    // Fallback to avoid serialization crashes on unexpected objects.
    return value.toString();
  }

  static Future<Map<String, String>> getHeaders() async {
    final token = await getAccessToken() ?? '';
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  static Future<void> saveTokens(
    String accessToken,
    String refreshToken,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', accessToken);
    await prefs.setString('refresh_token', refreshToken);
  }

  static Future<void> clearTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
    await prefs.remove('user_data');
    await ts.ThemeService.setGender(null);
  }

  static Future<Map<String, dynamic>?> getUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final userDataString = prefs.getString('user_data');
    if (userDataString != null && userDataString.isNotEmpty) {
      final decoded = json.decode(userDataString) as Map<String, dynamic>;
      // Appliquer la correction d'encodage sur les données utilisateur
      return EncodingHelper.fixMapEncoding(decoded);
    }
    return null;
  }

  static Future<int?> getUserId() async {
    final data = await getUserData();
    if (data == null) return null;
    final id = data['id'];
    if (id is int) return id;
    if (id is String) return int.tryParse(id);
    return null;
  }

  static Future<void> saveUserData(Map<String, dynamic> userData) async {
    final prefs = await SharedPreferences.getInstance();
    // Corriger l'encodage avant de sauvegarder
    final fixedData = EncodingHelper.fixMapEncoding(userData);
    await prefs.setString('user_data', json.encode(_toJsonSafe(fixedData)));
  }

  static Future<String?> getAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('access_token');
    if (cached != null && cached.isNotEmpty) return cached;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final idToken = await user.getIdToken();
    if (idToken != null && idToken.isNotEmpty) {
      await prefs.setString('access_token', idToken);
    }
    return idToken;
  }

  static Future<String?> getRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('refresh_token');
  }
}

class AuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final CollectionReference<Map<String, dynamic>> _users =
      FirebaseFirestore.instance.collection('users');
  static final CollectionReference<Map<String, dynamic>> _usernames =
      FirebaseFirestore.instance.collection('usernames');

  static int _uidToStableInt(String uid) {
    var hash = 0;
    for (final c in uid.codeUnits) {
      hash = ((hash * 31) + c) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static String _firebaseErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Adresse email invalide.';
      case 'user-disabled':
        return 'Ce compte est desactive.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Identifiants invalides.';
      case 'email-already-in-use':
        return 'Cet email est deja utilise.';
      case 'weak-password':
        return 'Mot de passe trop faible (minimum 6 caracteres).';
      case 'too-many-requests':
        return 'Trop de tentatives. Reessayez plus tard.';
      default:
        return e.message ?? 'Erreur d authentication.';
    }
  }

  static String _normalizeNameKey(String value) {
    final lower = value.trim().toLowerCase();
    const map = {"'": '', '-': '', ' ': ''};
    final sb = StringBuffer();
    for (final ch in lower.split('')) {
      sb.write(map[ch] ?? ch);
    }
    return sb.toString();
  }

  static String _normalizeUsername(String value) {
    return value.trim().toLowerCase();
  }

  static Future<bool> _isUsernameTaken(String username) async {
    final normalized = _normalizeUsername(username);
    if (normalized.isEmpty) return false;

    final byLower = await _users
        .where('username_lower', isEqualTo: normalized)
        .limit(1)
        .get();
    if (byLower.docs.isNotEmpty) return true;

    final byLegacy = await _users
        .where('username', isEqualTo: normalized)
        .limit(1)
        .get();
    return byLegacy.docs.isNotEmpty;
  }

  static Future<void> _releaseStaleUsernameIfNeeded(String username) async {
    final normalized = _normalizeUsername(username);
    if (normalized.isEmpty) return;

    String ownerUid = '';
    Map<String, dynamic>? ownerData;

    final claimRef = _usernames.doc(normalized);
    final claimSnap = await claimRef.get();
    if (claimSnap.exists && claimSnap.data() != null) {
      ownerUid = (claimSnap.data()!['uid'] ?? '').toString();
    }

    if (ownerUid.isNotEmpty) {
      final snap = await _users.doc(ownerUid).get();
      if (snap.exists && snap.data() != null) {
        ownerData = snap.data();
      }
    }

    if (ownerData == null) {
      final byLower = await _users
          .where('username_lower', isEqualTo: normalized)
          .limit(1)
          .get();
      if (byLower.docs.isNotEmpty) {
        ownerUid = byLower.docs.first.id;
        ownerData = byLower.docs.first.data();
      }
    }

    if (ownerData == null || ownerUid.isEmpty) return;

    // We only auto-release usernames for profiles already marked inactive.
    // `fetchSignInMethodsForEmail` can return empty with some auth settings
    // (email enumeration protection), which caused valid active users to be released.
    final stale = ownerData['is_active'] == false;

    if (!stale) return;

    final ts = DateTime.now().millisecondsSinceEpoch;
    final replacement = 'deleted_${normalized}_$ts';
    await _users.doc(ownerUid).set({
      'username': replacement,
      'username_lower': replacement,
      'first_name': replacement,
      'first_name_lower': replacement,
      'is_active': false,
      'username_released_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    try {
      final claimUid = (claimSnap.data()?['uid'] ?? '').toString();
      if (claimSnap.exists && (claimUid.isEmpty || claimUid == ownerUid)) {
        await claimRef.delete();
      }
    } catch (_) {}
  }

  static Future<void> _claimUsername({
    required String username,
    required String uid,
  }) async {
    final normalized = _normalizeUsername(username);
    if (normalized.isEmpty) {
      throw Exception('Pseudo invalide.');
    }
    final ref = _usernames.doc(normalized);
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final existingUid = (snap.data()?['uid'] ?? '').toString();
      if (snap.exists && existingUid.isNotEmpty && existingUid != uid) {
        throw Exception('Ce pseudo est deja utilise. Choisissez-en un autre.');
      }
      tx.set(ref, {
        'username': normalized,
        'uid': uid,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _findUsersByNameFallback(String raw) async {
    final wanted = _normalizeNameKey(raw);
    final matches = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    QueryDocumentSnapshot<Map<String, dynamic>>? lastDoc;
    const int pageSize = 300;
    const int maxScanned = 3000;
    var scanned = 0;

    while (scanned < maxScanned) {
      Query<Map<String, dynamic>> pageQuery = _users.limit(pageSize);
      if (lastDoc != null) {
        pageQuery = pageQuery.startAfterDocument(lastDoc);
      }

      final page = await pageQuery.get();
      if (page.docs.isEmpty) break;

      for (final doc in page.docs) {
        final data = doc.data();
        final firstName = (data['first_name'] ?? '').toString();
        final username = (data['username'] ?? '').toString();
        if (_normalizeNameKey(firstName) == wanted ||
            _normalizeNameKey(username) == wanted) {
          matches.add(doc);
        }
      }

      scanned += page.docs.length;
      lastDoc = page.docs.last;
      if (page.docs.length < pageSize) break;
    }

    return matches;
  }

  static String _normalizeBirthDate(dynamic value) {
    if (value == null) return '';
    if (value is Timestamp) {
      final d = value.toDate();
      return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
    final s = value.toString().trim();
    if (s.isEmpty) return '';
    if (s.length >= 10) return s.substring(0, 10);
    return s;
  }

  static Future<Map<String, dynamic>> _userPayload({
    required User user,
    required Map<String, dynamic> profile,
  }) async {
    final firstName = (profile['first_name'] ?? '').toString();
    final lastName = (profile['last_name'] ?? '').toString();
    final gender = (profile['gender'] ?? '').toString();
    final rawRole = (profile['role'] ?? '').toString().trim().toLowerCase();
    final isSuperAdmin = profile['is_super_admin'] == true;
    final role = isSuperAdmin
        ? 'super_admin'
        : (rawRole.isEmpty ? 'user' : rawRole);
    final phone = (profile['phone'] ?? '').toString();
    final birthDate = _normalizeBirthDate(profile['birth_date']);
    final isActive = profile['is_active'] != false;
    final username = (profile['username'] ?? '').toString();
    final profileImageUrl =
        (profile['profile_image_url'] ?? profile['profile_image'])?.toString();
    final coverImageUrl = (profile['cover_image_url'] ?? profile['cover_image'])
        ?.toString();

    // =====================================================================
    // CORRECTION: Prioriser les valeurs du cache local pour career et religion
    // Cela garantit que les données sauvegardées via le formulaire sont toujours utilisées
    // =====================================================================

    // Essayer d'abord de lire depuis le cache local SharedPreferences
    String? cachedCareer;
    String? cachedReligion;
    String? cachedInterest;
    try {
      final prefs = await SharedPreferences.getInstance();
      cachedCareer = prefs.getString('last_career');
      cachedReligion = prefs.getString('last_religion');
      cachedInterest = prefs.getString('last_interest');
    } catch (_) {}

    // Si le cache n'existe pas, essayer ApiService.getUserData()
    if ((cachedCareer?.isEmpty ?? true) || (cachedReligion?.isEmpty ?? true)) {
      try {
        final apiCache = await ApiService.getUserData();
        if (apiCache != null) {
          cachedCareer ??= (apiCache['career'] ?? '').toString().trim();
          cachedReligion ??= (apiCache['religion'] ?? '').toString().trim();
          cachedInterest ??= (apiCache['interest'] ?? '').toString().trim();
        }
      } catch (_) {}
    }

    // Valeurs par défaut du profil Firestore
    final profileCareer = (profile['career'] ?? '').toString().trim();
    final profileReligion = (profile['religion'] ?? '').toString().trim();

    // Utiliser le cache en priorité, sinon le profil
    final careerValue = (cachedCareer?.isNotEmpty == true)
        ? cachedCareer!
        : profileCareer;
    final religionValue = (cachedReligion?.isNotEmpty == true)
        ? cachedReligion!
        : profileReligion;

    // Construire interest en priorité depuis le cache
    String? interestValue = cachedInterest?.isNotEmpty == true
        ? cachedInterest
        : null;

    if (interestValue == null || interestValue.isEmpty) {
      const interestKeys = [
        'interest',
        'center_of_interest',
        'centre_of_interest',
        'center_of_interet',
        'centre_interet',
        'interests',
      ];
      for (final key in interestKeys) {
        if (profile.containsKey(key)) {
          final raw = profile[key];
          if (raw != null) {
            final value = raw.toString().trim();
            if (value.isNotEmpty) {
              interestValue = value;
              break;
            }
          }
        }
      }
    }

    if (interestValue == null || interestValue.isEmpty) {
      if (careerValue.isNotEmpty && religionValue.isNotEmpty) {
        interestValue = 'Carrière: $careerValue; Religion: $religionValue';
      }
    }

    return {
      'id': profile['id'] is int ? profile['id'] : _uidToStableInt(user.uid),
      'uid': user.uid,
      'email': user.email ?? '',
      'first_name': firstName,
      'last_name': lastName,
      'phone': phone,
      'birth_date': birthDate,
      'gender': gender,
      'username': username,
      'role': role,
      'is_super_admin': isSuperAdmin,
      'is_active': isActive,
      'profile_image_url': profileImageUrl ?? '',
      'profile_image': profileImageUrl ?? '',
      'cover_image_url': coverImageUrl ?? '',
      'cover_image': coverImageUrl ?? '',
      // TOUJOURS inclure interest, career et religion pour garantir la persistance
      'interest': interestValue ?? '',
      'career': careerValue,
      'religion': religionValue,
    };
  }

  static Future<Map<String, dynamic>> _loadOrCreateProfile(User user) async {
    final ref = _users.doc(user.uid);
    final snap = await ref.get();
    if (snap.exists) {
      final existing = snap.data() ?? <String, dynamic>{};
      final cached = await ApiService.getUserData();
      final cachedFirstName = (cached?['first_name'] ?? '').toString().trim();
      final cachedLastName = (cached?['last_name'] ?? '').toString().trim();
      final emailLocal = (user.email ?? '').split('@').first.trim();
      final fallbackFirstName = cachedFirstName.isNotEmpty
          ? cachedFirstName
          : (emailLocal.isNotEmpty ? emailLocal : '');
      final fallbackLastName = cachedLastName;

      // Pour career et religion, on utilise le cache comme fallback si Firestore ne les a pas
      final cachedCareer = (cached?['career'] ?? '').toString().trim();
      final cachedReligion = (cached?['religion'] ?? '').toString().trim();
      final cachedInterest = (cached?['interest'] ?? '').toString().trim();

      final normalized = <String, dynamic>{
        'id': _uidToStableInt(user.uid),
        'uid': user.uid,
        'email': user.email ?? '',
        'first_name': fallbackFirstName,
        'last_name': fallbackLastName,
        'phone': '',
        'birth_date': '',
        'gender': '',
        'username': fallbackFirstName.toLowerCase(),
        'username_lower': fallbackFirstName.toLowerCase(),
        'role': 'user',
        'is_active': true,
        'is_online': false,
        'first_name_lower': fallbackFirstName.toLowerCase(),
        ...existing,
      };

      // =====================================================================
      // CORRECTION: Utiliser TOUJOURS les valeurs du cache si elles existent
      // Cela garantit que les données sauvegardées sont correctement chargées
      // =====================================================================

      // Pour career: utiliser le cache si présent, sinon garder valeur Firestore
      if (cachedCareer.isNotEmpty) {
        normalized['career'] = cachedCareer;
      } else if ((normalized['career'] ?? '').toString().trim().isEmpty) {
        normalized['career'] = '';
      }

      // Pour religion: utiliser le cache si présent, sinon garder valeur Firestore
      if (cachedReligion.isNotEmpty) {
        normalized['religion'] = cachedReligion;
      } else if ((normalized['religion'] ?? '').toString().trim().isEmpty) {
        normalized['religion'] = '';
      }

      // Pour interest: utiliser le cache si présent, sinon garder valeur Firestore
      if (cachedInterest.isNotEmpty) {
        normalized['interest'] = cachedInterest;
      } else if ((normalized['interest'] ?? '').toString().trim().isEmpty) {
        normalized['interest'] = '';
      }

      if ((normalized['first_name'] ?? '').toString().trim().isEmpty &&
          fallbackFirstName.isNotEmpty) {
        normalized['first_name'] = fallbackFirstName;
      }
      if ((normalized['last_name'] ?? '').toString().trim().isEmpty &&
          fallbackLastName.isNotEmpty) {
        normalized['last_name'] = fallbackLastName;
      }
      if ((normalized['username'] ?? '').toString().trim().isEmpty &&
          fallbackFirstName.isNotEmpty) {
        normalized['username'] = fallbackFirstName.toLowerCase();
      }
      if ((existing['first_name_lower'] ?? '').toString().isEmpty) {
        normalized['first_name_lower'] = (normalized['first_name'] ?? '')
            .toString()
            .toLowerCase();
      }
      if ((existing['username_lower'] ?? '').toString().isEmpty) {
        normalized['username_lower'] = (normalized['username'] ?? '')
            .toString()
            .toLowerCase();
      }
      if (normalized['is_super_admin'] == true &&
          (normalized['role'] ?? '').toString().toLowerCase() !=
              'super_admin') {
        normalized['role'] = 'super_admin';
      }

      final updates = <String, dynamic>{};
      void putIfChanged(String key, dynamic value) {
        if (existing[key] != value) {
          updates[key] = value;
        }
      }

      putIfChanged('id', normalized['id']);
      putIfChanged('uid', normalized['uid']);
      putIfChanged('email', normalized['email']);
      putIfChanged('first_name', normalized['first_name']);
      putIfChanged('last_name', normalized['last_name']);
      putIfChanged('phone', normalized['phone']);
      putIfChanged('birth_date', normalized['birth_date']);
      putIfChanged('gender', normalized['gender']);
      putIfChanged('username', normalized['username']);
      putIfChanged('username_lower', normalized['username_lower']);
      putIfChanged('role', normalized['role']);
      putIfChanged('is_active', normalized['is_active']);
      putIfChanged('is_online', normalized['is_online'] == true);
      putIfChanged('first_name_lower', normalized['first_name_lower']);

      // =====================================================================
      // CORRECTION: Synchronisation FORCÉE depuis le cache vers Firestore
      // Si le cache a des valeurs, TOUJOURS les écrire dans Firestore
      // =====================================================================

      final existingCareer = (existing['career'] ?? '').toString().trim();
      final existingReligion = (existing['religion'] ?? '').toString().trim();
      final existingInterest = (existing['interest'] ?? '').toString().trim();

      // Si le cache a des valeurs不同的, ecraser les valeurs Firestore
      if (cachedCareer.isNotEmpty) {
        updates['career'] = cachedCareer;
      }
      if (cachedReligion.isNotEmpty) {
        updates['religion'] = cachedReligion;
      }
      if (cachedInterest.isNotEmpty) {
        updates['interest'] = cachedInterest;
      }

      if (updates.isNotEmpty) {
        updates['updated_at'] = FieldValue.serverTimestamp();
        await ref.set(updates, SetOptions(merge: true));
      }
      return normalized;
    }

    final now = FieldValue.serverTimestamp();
    final profile = <String, dynamic>{
      'id': _uidToStableInt(user.uid),
      'uid': user.uid,
      'email': user.email ?? '',
      'first_name': user.displayName?.trim() ?? '',
      'last_name': '',
      'phone': '',
      'birth_date': '',
      'gender': '',
      'username': (user.displayName ?? '').trim().toLowerCase(),
      'username_lower': (user.displayName ?? '').trim().toLowerCase(),
      'role': 'user',
      'is_active': true,
      'is_online': false,
      'first_name_lower': (user.displayName ?? '').trim().toLowerCase(),
      'created_at': now,
      'updated_at': now,
    };
    await ref.set(profile, SetOptions(merge: true));
    return profile;
  }

  static Future<void> _ensureSuperAdminRole(User user) async {
    final ref = _users.doc(user.uid);
    final snap = await ref.get();
    final data = snap.data() ?? <String, dynamic>{};
    final firstName = (data['first_name'] ?? '').toString().toLowerCase();
    final username = (data['username'] ?? '').toString().toLowerCase();
    final shouldPromote =
        SuperAdminConfig.isBootstrapEmail(user.email) ||
        SuperAdminConfig.isBootstrapUsername(firstName) ||
        SuperAdminConfig.isBootstrapUsername(username);
    if (!shouldPromote) return;

    await ref.set({
      'role': 'super_admin',
      'is_super_admin': true,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<Map<String, dynamic>> _completeLogin(User user) async {
    final profile = await _loadOrCreateProfile(user);
    final firstName = (profile['first_name'] ?? '').toString().toLowerCase();
    final username = (profile['username'] ?? '').toString().toLowerCase();
    final shouldPromote =
        SuperAdminConfig.isBootstrapEmail(user.email) ||
        SuperAdminConfig.isBootstrapUsername(firstName) ||
        SuperAdminConfig.isBootstrapUsername(username);
    if (shouldPromote && (profile['role'] ?? '').toString() != 'super_admin') {
      profile['role'] = 'super_admin';
      profile['is_super_admin'] = true;
      unawaited(
        _users
            .doc(user.uid)
            .set({
              'role': 'super_admin',
              'is_super_admin': true,
              'updated_at': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true))
            .catchError((_) {}),
      );
    }

    final normalizedUsername = _normalizeUsername(
      (profile['username'] ?? profile['first_name'] ?? '').toString(),
    );
    if (normalizedUsername.isNotEmpty) {
      unawaited(
        _claimUsername(
          username: normalizedUsername,
          uid: user.uid,
        ).catchError((_) {}),
      );
    }

    unawaited(FirestoreSocialService.setMyPresence(true));
    final userData = await _userPayload(user: user, profile: profile);
    userData['is_online'] = true;
    final idToken = await user.getIdToken();
    await ApiService.saveTokens(idToken ?? '', '');
    await ApiService.saveUserData(userData);
    await ts.ThemeService.setGender(userData['gender']?.toString());

    // Enregistrer la session persistante
    await SessionService.startSession(user.uid);

    unawaited(
      FirebaseService.configureForLoggedInUser()
          .timeout(Duration(seconds: 2))
          .catchError((_) {}),
    );

    return {
      'success': true,
      'data': {'access': idToken ?? '', 'refresh': '', 'user': userData},
    };
  }

  static Future<Map<String, dynamic>> refreshToken() async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return {'success': false, 'error': 'Aucun utilisateur connecte'};
      }
      final token = await user.getIdToken(true);
      await ApiService.saveTokens(token ?? '', '');
      return {
        'success': true,
        'data': {'access': token ?? ''},
      };
    } catch (e) {
      // En cas d'erreur, vérifier si la session est encore valide
      final isValid = await SessionService.isSessionValid();
      if (!isValid) {
        // Session perdue, nettoyer
        await SessionService.endSession();
      }
      return {'success': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    required String username,
    required String lastName,
    required String phone,
    required DateTime birthDate,
    required String gender,
  }) async {
    try {
      final normalizedUsername = _normalizeUsername(username);
      if (normalizedUsername.isEmpty) {
        return {
          'success': false,
          'error': {'detail': 'Pseudo requis.'},
        };
      }
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        return {
          'success': false,
          'error': {'detail': 'Creation du compte echouee.'},
        };
      }

      await user.updateDisplayName(normalizedUsername);
      try {
        await _claimUsername(username: normalizedUsername, uid: user.uid);
      } catch (e) {
        await user.delete();
        return {
          'success': false,
          'error': {'detail': e.toString().replaceFirst('Exception: ', '')},
        };
      }

      final now = FieldValue.serverTimestamp();
      final isBootstrap =
          SuperAdminConfig.isBootstrapEmail(user.email) ||
          SuperAdminConfig.isBootstrapUsername(normalizedUsername);
      final role = isBootstrap ? 'super_admin' : 'user';
      final profile = <String, dynamic>{
        'id': _uidToStableInt(user.uid),
        'uid': user.uid,
        'email': user.email ?? email,
        'first_name': normalizedUsername,
        'last_name': lastName.trim(),
        'phone': phone.trim(),
        'birth_date': birthDate.toIso8601String().split('T')[0],
        'gender': gender,
        'username': normalizedUsername,
        'username_lower': normalizedUsername,
        'role': role,
        'is_super_admin': role == 'super_admin',
        'is_active': true,
        'is_online': false,
        'first_name_lower': normalizedUsername,
        'created_at': now,
        'updated_at': now,
      };
      await _users.doc(user.uid).set(profile, SetOptions(merge: true));

      return _completeLogin(user);
    } on FirebaseAuthException catch (e) {
      return {
        'success': false,
        'error': {'detail': _firebaseErrorMessage(e)},
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        return {
          'success': false,
          'error': {'detail': 'Connexion echouee.'},
        };
      }
      return _completeLogin(user);
    } on FirebaseAuthException catch (e) {
      return {
        'success': false,
        'error': {'detail': _firebaseErrorMessage(e)},
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> loginWithUsername({
    required String username,
    required String password,
  }) async {
    try {
      final raw = username.trim();
      final value = _normalizeUsername(raw);
      if (raw.isEmpty) {
        return {
          'success': false,
          'error': {'detail': 'Pseudo requis.'},
        };
      }

      // Allow users to type email in the "pseudo" field.
      if (raw.contains('@')) {
        return login(email: raw, password: password);
      }

      // Allow special admin usernames (e.g. "admin" -> admin@gmail.com).
      final aliasEmail = SuperAdminConfig.emailForUsername(raw);
      if (aliasEmail != null && aliasEmail.isNotEmpty) {
        final aliasResult = await login(email: aliasEmail, password: password);
        if (aliasResult['success'] == true) return aliasResult;
      }

      // 1) First, resolve via unique username claim document.
      final attemptedEmails = <String>{};
      final claimSnap = await _usernames.doc(value).get();
      if (claimSnap.exists && claimSnap.data() != null) {
        final uid = (claimSnap.data()!['uid'] ?? '').toString().trim();
        if (uid.isNotEmpty) {
          final userSnap = await _users.doc(uid).get();
          final data = userSnap.data();
          final email = (data?['email'] ?? '').toString().trim();
          final isActive = data?['is_active'] != false;
          if (email.isNotEmpty && isActive) {
            attemptedEmails.add(email.toLowerCase());
            final result = await login(email: email, password: password);
            if (result['success'] == true) return result;
          }
        }
      }

      if (attemptedEmails.isEmpty) {
        final legacyClaims = await _usernames
            .where('username', isEqualTo: value)
            .limit(5)
            .get();
        for (final claim in legacyClaims.docs) {
          final uid = (claim.data()['uid'] ?? '').toString().trim();
          if (uid.isEmpty) continue;
          final userSnap = await _users.doc(uid).get();
          final data = userSnap.data();
          final email = (data?['email'] ?? '').toString().trim();
          final isActive = data?['is_active'] != false;
          if (email.isEmpty || !isActive) continue;
          final key = email.toLowerCase();
          if (attemptedEmails.contains(key)) continue;
          attemptedEmails.add(key);
          final result = await login(email: email, password: password);
          if (result['success'] == true) return result;
        }
      }

      // 2) Legacy fallback queries for older documents.
      var query = await _users
          .where('username_lower', isEqualTo: value)
          .limit(10)
          .get();

      if (query.docs.isEmpty) {
        query = await _users
            .where('username', isEqualTo: value)
            .limit(10)
            .get();
      }

      if (query.docs.isEmpty) {
        query = await _users.where('username', isEqualTo: raw).limit(10).get();
      }

      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name_lower', isEqualTo: value)
            .limit(10)
            .get();
      }

      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name', isEqualTo: value)
            .limit(10)
            .get();
      }

      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name', isEqualTo: raw)
            .limit(10)
            .get();
      }

      // Fallback for old records (missing *_lower fields / accents / spacing differences).
      if (query.docs.isEmpty) {
        final matches = await _findUsersByNameFallback(raw);
        if (matches.isNotEmpty) {
          for (final doc in matches) {
            final data = doc.data();
            final email = (data['email'] ?? '').toString().trim();
            if (email.isEmpty) continue;
            final result = await login(email: email, password: password);
            if (result['success'] == true) {
              return result;
            }
          }
          return {
            'success': false,
            'error': {
              'detail':
                  // 'Compte trouve, mais mot de passe invalide ou compte non migre vers Firebase Auth.',
                  'nom d\'utilisateur ou mot de passe incorrect',
            },
          };
        }
      }

      if (query.docs.isEmpty && attemptedEmails.isEmpty) {
        return {
          'success': false,
          'error': {
            'detail':
                'Utilisateur introuvable. Verifie le pseudo exact ou connecte-toi avec email.',
          },
        };
      }

      for (final doc in query.docs) {
        final data = doc.data();
        if (data['is_active'] == false) continue;
        final email = (data['email'] ?? '').toString().trim();
        if (email.isEmpty) continue;
        final key = email.toLowerCase();
        if (attemptedEmails.contains(key)) continue;
        attemptedEmails.add(key);
        final result = await login(email: email, password: password);
        if (result['success'] == true) {
          return result;
        }
      }

      return {
        'success': false,
        'error': {
          'detail':
              // 'Compte trouve, mais mot de passe invalide ou compte non migre vers Firebase Auth.',
              'nom d\'utilisateur ou mot de passe incorrect',
        },
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> loginWithFirstName({
    required String firstName,
    required String password,
  }) async {
    return loginWithUsername(username: firstName, password: password);
  }

  static Future<Map<String, dynamic>> loginWithFirebase({
    required String email,
    required String password,
  }) async {
    return login(email: email, password: password);
  }

  static Future<String?> _resolveResetEmail(String identifier) async {
    final raw = identifier.trim();
    if (raw.isEmpty) return null;

    final candidates = <String>{};
    void collectFromData(Map<String, dynamic>? data) {
      if (data == null) return;
      if (data['is_active'] == false) return;
      final email = (data['email'] ?? '').toString().trim();
      if (email.isNotEmpty) {
        candidates.add(email);
      }
    }

    if (raw.contains('@')) {
      final direct = await _users.where('email', isEqualTo: raw).limit(1).get();
      if (direct.docs.isNotEmpty) {
        collectFromData(direct.docs.first.data());
      }
      if (candidates.isEmpty) {
        final lower = raw.toLowerCase();
        final byLower = await _users
            .where('email', isEqualTo: lower)
            .limit(1)
            .get();
        if (byLower.docs.isNotEmpty) {
          collectFromData(byLower.docs.first.data());
        }
      }
      if (candidates.isNotEmpty) return candidates.first;
    }

    final value = _normalizeUsername(raw);

    final aliasEmail = SuperAdminConfig.emailForUsername(raw);
    if (aliasEmail != null && aliasEmail.isNotEmpty) {
      final aliasQuery = await _users
          .where('email', isEqualTo: aliasEmail)
          .limit(1)
          .get();
      if (aliasQuery.docs.isNotEmpty) {
        collectFromData(aliasQuery.docs.first.data());
      }
    }

    final claimSnap = await _usernames.doc(value).get();
    if (claimSnap.exists && claimSnap.data() != null) {
      final uid = (claimSnap.data()!['uid'] ?? '').toString().trim();
      if (uid.isNotEmpty) {
        final userSnap = await _users.doc(uid).get();
        collectFromData(userSnap.data());
      }
    }

    if (candidates.isEmpty) {
      final legacyClaims = await _usernames
          .where('username', isEqualTo: value)
          .limit(5)
          .get();
      for (final claim in legacyClaims.docs) {
        final uid = (claim.data()['uid'] ?? '').toString().trim();
        if (uid.isEmpty) continue;
        final userSnap = await _users.doc(uid).get();
        collectFromData(userSnap.data());
      }
    }

    if (candidates.isEmpty) {
      var query = await _users
          .where('username_lower', isEqualTo: value)
          .limit(10)
          .get();
      if (query.docs.isEmpty) {
        query = await _users
            .where('username', isEqualTo: value)
            .limit(10)
            .get();
      }
      if (query.docs.isEmpty) {
        query = await _users.where('username', isEqualTo: raw).limit(10).get();
      }
      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name_lower', isEqualTo: value)
            .limit(10)
            .get();
      }
      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name', isEqualTo: value)
            .limit(10)
            .get();
      }
      if (query.docs.isEmpty) {
        query = await _users
            .where('first_name', isEqualTo: raw)
            .limit(10)
            .get();
      }
      for (final doc in query.docs) {
        collectFromData(doc.data());
      }
    }

    if (candidates.isEmpty) {
      final fallbackMatches = await _findUsersByNameFallback(raw);
      for (final doc in fallbackMatches) {
        collectFromData(doc.data());
      }
    }

    if (candidates.isEmpty) return null;
    return candidates.first;
  }

  static Future<bool> _hasFirestoreUserWithUid(String email) async {
    final snapshot = await _users
        .where('email', isEqualTo: email)
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return false;
    final data = snapshot.docs.first.data();
    if (data['is_active'] == false) return false;
    final uid = (data['uid'] ?? '').toString().trim();
    return uid.isNotEmpty;
  }

  static Future<bool?> _hasFirebaseAuthAccount(String email) async {
    try {
      final probePassword =
          '__probe__${DateTime.now().millisecondsSinceEpoch}__';
      final cred = await _auth.signInWithEmailAndPassword(
        email: email,
        password: probePassword,
      );
      if (cred.user != null) {
        await _auth.signOut();
      }
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return false;
      if (e.code == 'wrong-password' ||
          e.code == 'invalid-credential' ||
          e.code == 'invalid-login-credentials' ||
          e.code == 'too-many-requests') {
        return true;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> sendPasswordReset({
    required String identifier,
  }) async {
    final normalizedIdentifier = identifier.trim();
    if (normalizedIdentifier.isEmpty) {
      return {
        'success': false,
        'error': {'detail': 'Veuillez renseigner votre email ou votre pseudo.'},
      };
    }
    try {
      final targetEmail = await _resolveResetEmail(normalizedIdentifier);
      if (targetEmail == null || targetEmail.isEmpty) {
        return {
          'success': false,
          'error': {
            'detail':
                'Aucun compte actif trouvé avec cet identifiant. Vérifiez votre email/pseudo.',
          },
        };
      }
      if (targetEmail.toLowerCase().endsWith('@youlove.local')) {
        return {
          'success': false,
          'error': {
            'detail':
                'Ce compte a été créé sans email réel. Impossible d\'envoyer le lien. Créez un nouveau compte avec une vraie adresse email.',
          },
        };
      }
      final linkedToUid = await _hasFirestoreUserWithUid(targetEmail);
      if (!linkedToUid) {
        return {
          'success': false,
          'error': {
            'detail':
                'Compte trouvé en base mais non lié à un compte d\'authentification. La réinitialisation par email est impossible.',
          },
        };
      }
      final authExists = await _hasFirebaseAuthAccount(targetEmail);
      if (authExists == false) {
        return {
          'success': false,
          'error': {
            'detail':
                'Ce compte n\'existe pas dans Firebase Auth. La réinitialisation par email ne peut pas être envoyée.',
          },
        };
      }
      debugPrint('[sendPasswordReset] Tentative d\'envoi vers: $targetEmail');
      await _auth.sendPasswordResetEmail(email: targetEmail);
      debugPrint(
        '[sendPasswordReset] Email de réinitialisation envoyé avec succès à: $targetEmail',
      );
      return {'success': true, 'email': targetEmail};
    } on FirebaseAuthException catch (e) {
      return {
        'success': false,
        'error': {'detail': _firebaseErrorMessage(e)},
      };
    } catch (e) {
      return {
        'success': false,
        'error': {'detail': e.toString()},
      };
    }
  }

  static Future<void> logout() async {
    try {
      await FirestoreSocialService.setMyPresence(false);
    } catch (_) {}
    try {
      await FirebaseService.unregisterCurrentToken();
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (_) {}
    await ApiService.clearTokens();
    // Terminer la session persistante
    await SessionService.endSession();
  }

  static Future<bool> isLoggedIn() async {
    // Utiliser le service de session pour vérifier la connexion
    return await SessionService.isSessionValid();
  }

  static Future<Map<String, dynamic>> checkAge() async {
    try {
      final profile = await getProfile();
      if (profile['success'] != true) {
        return {
          'is_adult': false,
          'error': profile['error'] ?? 'Session expiree',
        };
      }

      final data = profile['data'] as Map<String, dynamic>;
      final birth = _normalizeBirthDate(data['birth_date']);
      if (birth.isEmpty) {
        return {'is_adult': false, 'error': 'Date de naissance manquante'};
      }

      final date = DateTime.tryParse(birth);
      if (date == null) {
        return {'is_adult': false, 'error': 'Date de naissance invalide'};
      }

      final now = DateTime.now();
      var age = now.year - date.year;
      final hasHadBirthday =
          (now.month > date.month) ||
          (now.month == date.month && now.day >= date.day);
      if (!hasHadBirthday) age--;

      return {'is_adult': age >= 18, 'age': age};
    } catch (e) {
      return {'is_adult': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> getProfile() async {
    try {
      User? user = _auth.currentUser;
      if (user == null) {
        try {
          user = await _auth
              .authStateChanges()
              .firstWhere((u) => u != null)
              .timeout(Duration(seconds: 2));
        } catch (_) {}
      }
      if (user == null) {
        final cached = await ApiService.getUserData();
        if (cached != null && cached.isNotEmpty) {
          // Appliquer la correction d'encodage sur le profil récupéré du cache
          final fixedCached = EncodingHelper.fixMapEncoding(cached);
          return {'success': true, 'data': fixedCached};
        }
        return {'success': false, 'error': 'Session expiree'};
      }

      final profile = await _loadOrCreateProfile(user);
      final payload = await _userPayload(user: user, profile: profile);
      await ApiService.saveUserData(payload);
      await ts.ThemeService.setGender(payload['gender']?.toString());
      return {'success': true, 'data': payload};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }
}
