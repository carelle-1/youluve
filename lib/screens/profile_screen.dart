import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import 'package:image_picker/image_picker.dart';

import '../config/endpoints.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth_service.dart';

import '../services/user_service.dart';

import 'user_questions_form_screen.dart';

import 'custom_questions_screen.dart';

import '../models/social.dart';
import '../models/questionnaire.dart';

import 'profile_posts_screen.dart';

import 'binance_verification_screen.dart';

import 'package:video_player/video_player.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class ProfileScreen extends StatefulWidget {
  ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _loading = true;

  Map<String, dynamic> _profile = {};

  final _firstName = TextEditingController();

  final _lastName = TextEditingController();

  final _phone = TextEditingController();

  final TextEditingController _email = TextEditingController();

  String _gender = 'female';

  String? _birthDate;

  DateTime? _selectedDate;

  String? _interest;

  String? _interestFieldKey;

  String? _interestSelection;

  final TextEditingController _customInterestController =
      TextEditingController();

  List<String> _customInterestOptions = [];

  // Variables pour les centres d'intérêt (carrière, religion, ethnie)

  String? _career;

  String? _religion;

  String? _ethnie;

  final TextEditingController _careerController = TextEditingController();

  final TextEditingController _religionController = TextEditingController();

  final TextEditingController _ethnieController = TextEditingController();

  String? _avatarPath;

  String? _avatarUrl;

  String? _coverPath;

  String? _coverUrl;

  int? _age;

  bool _loadingPosts = true;

  List<PostItem> _posts = [];

  final ImagePicker _imagePicker = ImagePicker();

  int? _userId;

  static const List<String> _interestOptions = [
    'Sport',
    'Religion',
    'Musique',
    'Cinema',
    'Voyage',
    'Lecture',
    'Cuisine',
    'Technologie',
    'Art',
    'Mode',
    'Jeux video',
    'Fitness',
  ];

  @override
  void initState() {
    super.initState();

    _initAvatar();

    _loadProfile();
    _loadCustomInterests();
  }

  Future<void> _initAvatar() async {
    if (_userId == null) {
      _userId = await ApiService.getUserId();
    }

    await _loadSavedAvatar();
    await _loadSavedCover();
  }

  Future<void> _loadSavedAvatar() async {
    final id = _userId;

    if (id == null) return;

    final prefs = await SharedPreferences.getInstance();

    final url = prefs.getString('avatar_url_$id');

    if (url != null && url.isNotEmpty) {
      setState(() {
        _avatarUrl = url;
      });
    }
  }

  Future<void> _saveAvatarUrl(String url) async {
    final id = _userId;

    if (id == null) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('avatar_url_$id', url);
  }

  Future<void> _loadSavedCover() async {
    final id = _userId;

    if (id == null) return;

    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString('cover_url_$id');

    if (url != null && url.isNotEmpty) {
      setState(() {
        _coverUrl = url;
      });
    }
  }

  Future<void> _saveCoverUrl(String url) async {
    final id = _userId;

    if (id == null) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cover_url_$id', url);
  }

  Future<void> _loadProfile() async {
    // =====================================================================
    // CORRECTION: Forcer le rechargement des données depuis toutes les sources
    // =====================================================================

    // D'abord, charger les centres d'intérêt depuis SharedPreferences (source locale fiable)
    await _loadCentreInteretFromPrefs();

    // Ensuite, charger le profil depuis AuthService
    final result = await AuthService.getProfile();

    if (result['success'] == true) {
      final data = result['data'] as Map<String, dynamic>;

      _profile = data;

      _userId = data['id'] is int
          ? data['id'] as int
          : int.tryParse(data['id']?.toString() ?? '');

      _age = data['age'] is int
          ? data['age'] as int
          : int.tryParse(data['age']?.toString() ?? '');

      final serverUrl = (data['profile_image_url'] ?? data['profile_image'])
          ?.toString();

      if (serverUrl != null && serverUrl.isNotEmpty) {
        _avatarUrl = serverUrl;

        await _saveAvatarUrl(serverUrl);
      }

      _coverUrl = (data['cover_image_url'] ?? data['cover_image'])?.toString();
      if (_coverUrl != null && _coverUrl!.isNotEmpty) {
        await _saveCoverUrl(_coverUrl!);
      }

      _firstName.text = (data['first_name'] ?? '').toString();

      _lastName.text = (data['last_name'] ?? '').toString();

      _phone.text = (data['phone'] ?? '').toString();

      _email.text = (data['email'] ?? '').toString();

      _gender = (data['gender'] ?? 'female').toString();

      _birthDate = data['birth_date']?.toString();

      _career = data['career']?.toString();

      _religion = data['religion']?.toString();

      _ethnie = data['ethnie']?.toString() ?? data['village']?.toString();

      // Initialiser les contrôleurs avec les valeurs du serveur
      _careerController.text = _career ?? '';
      _religionController.text = _religion ?? '';
      _ethnieController.text = _ethnie ?? '';

      final extracted = _extractInterestValue(data);
      if (extracted != null) {
        _interest = extracted.key;
        _interestFieldKey = extracted.value;
        _interestSelection = _interest;
        _customInterestController.text = _interest ?? '';
        await _persistLastInterest(_interest ?? '');
      } else {
        final cachedInterest = await _loadLastInterest();
        if (cachedInterest != null) {
          _interest = cachedInterest;
          _interestSelection = cachedInterest;
          _customInterestController.text = cachedInterest;
        }
      }
    } else {
      final cached = await ApiService.getUserData();
      if (cached != null && cached.isNotEmpty) {
        _profile = cached;
        _userId = cached['id'] is int
            ? cached['id'] as int
            : int.tryParse(cached['id']?.toString() ?? '');
        _firstName.text = (cached['first_name'] ?? '').toString();
        _lastName.text = (cached['last_name'] ?? '').toString();
        _phone.text = (cached['phone'] ?? '').toString();
        _email.text = (cached['email'] ?? '').toString();
        _gender = (cached['gender'] ?? 'female').toString();

        _birthDate = cached['birth_date']?.toString();

        _career = cached['career']?.toString();

        _religion = cached['religion']?.toString();

        _ethnie = cached['ethnie']?.toString() ?? cached['village']?.toString();

        // Initialiser les contrôleurs avec les valeurs cachées
        _careerController.text = _career ?? '';
        _religionController.text = _religion ?? '';
        _ethnieController.text = _ethnie ?? '';

        final extracted = _extractInterestValue(cached);
        if (extracted != null) {
          _interest = extracted.key;
          _interestFieldKey = extracted.value;
          _interestSelection = _interest;
          _customInterestController.text = _interest ?? '';
          await _persistLastInterest(_interest ?? '');
        } else {
          final cachedInterest = await _loadLastInterest();
          if (cachedInterest != null) {
            _interest = cachedInterest;
            _interestSelection = cachedInterest;
            _customInterestController.text = cachedInterest;
          }
        }
      }
    }

    // =====================================================================
    // CORRECTION: Recharger les centres d'intérêt APRÈS le chargement du profil
    // pour s'assurer que les valeurs sauvegardées sont bien affichées
    // =====================================================================
    await _loadCentreInteretFromPrefs();

    setState(() => _loading = false);

    await _loadSavedAvatar();
    await _loadSavedCover();
  }

  // Charger les centres d'intérêt depuis SharedPreferences
  Future<void> _loadCentreInteretFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final career = prefs.getString('last_career');
      final religion = prefs.getString('last_religion');
      final ethnie =
          prefs.getString('last_ethnie') ?? prefs.getString('last_village');

      debugPrint(
        '[ProfileScreen] _loadCentreInteretFromPrefs - AVANT setState - career: $career, religion: $religion, ethnie: $ethnie',
      );
      debugPrint(
        '[ProfileScreen] _loadCentreInteretFromPrefs - État actuel AVANT: _career: $_career, _religion: $_religion, _ethnie: $_ethnie',
      );

      if (mounted) {
        setState(() {
          _career = career;
          _religion = religion;
          _ethnie = ethnie;
        });

        // Initialiser les contrôleurs
        _careerController.text = career ?? '';
        _religionController.text = religion ?? '';
        _ethnieController.text = ethnie ?? '';

        debugPrint(
          '[ProfileScreen] _loadCentreInteretFromPrefs - APRÈS setState - _career: $_career, _religion: $_religion, _ethnie: $_ethnie',
        );
      }
    } catch (e) {
      debugPrint('[ProfileScreen] _loadCentreInteretFromPrefs - Erreur: $e');
    }
  }

  // Méthode publique pour forcer le rechargement des centres d'intérêt
  Future<void> refreshCentreInteret() async {
    await _loadCentreInteretFromPrefs();
  }

  Future<void> _loadCustomInterests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList('custom_interests') ?? [];
      setState(() {
        _customInterestOptions = stored
            .where((v) => v.trim().isNotEmpty)
            .toList();
      });
    } catch (_) {}
  }

  Future<void> _persistLastInterest(String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_interest', value.trim());
    } catch (_) {}
  }

  Future<String?> _loadLastInterest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString('last_interest');
      if (value != null && value.trim().isNotEmpty) return value.trim();
    } catch (_) {}
    return null;
  }

  Future<void> _saveCustomInterest(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getStringList('custom_interests') ?? [];
    if (!existing.contains(trimmed)) {
      existing.add(trimmed);
      await prefs.setStringList('custom_interests', existing);
    }
    if (!mounted) return;
    setState(() {
      _customInterestOptions = existing;
    });
  }

  MapEntry<String, String>? _extractInterestValue(Map<String, dynamic> data) {
    const interestKeys = [
      'interest',
      'center_of_interest',
      'centre_of_interest',
      'center_of_interet',
      'centre_interet',
      'interests',
    ];
    for (final key in interestKeys) {
      if (data.containsKey(key)) {
        final raw = data[key];
        if (raw != null) {
          final value = raw.toString().trim();
          if (value.isNotEmpty) {
            return MapEntry(value, key);
          }
        }
      }
    }
    return null;
  }

  Future<void> _loadMyPosts() async {
    if (_userId == null) return;

    setState(() => _loadingPosts = true);

    try {
      final posts = await UserService.getPosts(userId: _userId);

      if (mounted) {
        setState(() {
          _posts = posts;

          _loadingPosts = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingPosts = false);
      }
    }
  }

  Future<void> _saveProfile() async {
    try {
      String? interestToSave;
      final selection = (_interestSelection ?? _interest)?.trim();
      if (selection != null && selection.isNotEmpty) {
        if (selection == 'Autres') {
          final custom = _customInterestController.text.trim();
          if (custom.isEmpty) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Entrez votre centre d\'interet'),
                  backgroundColor: Colors.orange,
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              );
            }
            return;
          }
          interestToSave = custom;
          await _saveCustomInterest(custom);
        } else {
          interestToSave = selection;
        }
      }

      final profileData = {
        'first_name': _firstName.text.trim(),

        'last_name': _lastName.text.trim(),

        'phone': _phone.text.trim(),

        'gender': _gender,

        'career': _careerController.text.trim().isEmpty
            ? null
            : _careerController.text.trim(),

        'religion': _religionController.text.trim().isEmpty
            ? null
            : _religionController.text.trim(),

        'ethnie': _ethnieController.text.trim().isEmpty
            ? null
            : _ethnieController.text.trim(),
      };

      if (_selectedDate != null) {
        profileData['birth_date'] = _selectedDate!.toIso8601String();
      }
      if (interestToSave != null && interestToSave.isNotEmpty) {
        profileData['interest'] = interestToSave;
        profileData['interests'] = interestToSave;
        profileData['center_of_interest'] = interestToSave;
        profileData['centre_of_interest'] = interestToSave;
        await _persistLastInterest(interestToSave);
      }

      await UserService.updateProfile(profileData);

      // Mettre à jour les variables avec les nouvelles valeurs
      _career = _careerController.text.trim().isEmpty
          ? null
          : _careerController.text.trim();
      _religion = _religionController.text.trim().isEmpty
          ? null
          : _religionController.text.trim();
      _ethnie = _ethnieController.text.trim().isEmpty
          ? null
          : _ethnieController.text.trim();

      // Sauvegarder career, religion, ethnie dans SharedPreferences
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_career != null && _career!.isNotEmpty) {
          await prefs.setString('last_career', _career!);
        } else {
          await prefs.remove('last_career');
        }
        if (_religion != null && _religion!.isNotEmpty) {
          await prefs.setString('last_religion', _religion!);
        } else {
          await prefs.remove('last_religion');
        }
        if (_ethnie != null && _ethnie!.isNotEmpty) {
          await prefs.setString('last_ethnie', _ethnie!);
        } else {
          await prefs.remove('last_ethnie');
        }
      } catch (e) {
        debugPrint('Erreur sauvegarde centres d\'intérêt: $e');
      }

      if (mounted) {
        setState(() {
          _interest = interestToSave ?? _interest;
          _interestSelection = interestToSave ?? _interestSelection;
          if ((_interestSelection ?? '') == 'Autres') {
            _interestSelection = interestToSave;
          }
        });
        final messenger = ScaffoldMessenger.of(context);
        if (interestToSave != null && interestToSave.isNotEmpty) {
          messenger.showSnackBar(
            SnackBar(
              content: Text('Centre d\'interet enregistre avec succes'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text('Profil mis a jour avec succes'),
              backgroundColor: AppColors.primary,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }

        _loadProfile();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur: $e'),

            backgroundColor: Colors.red,

            behavior: SnackBarBehavior.floating,

            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,

      initialDate: _selectedDate ?? DateTime(2000),

      firstDate: DateTime(1900),

      lastDate: DateTime.now(),

      locale: Locale('fr', 'FR'),

      builder: (context, child) {
        return Theme(
          data: ThemeData.light().copyWith(
            colorScheme: ColorScheme.light(
              primary: AppColors.primary,

              onPrimary: Colors.white,
            ),

            dialogBackgroundColor: Colors.white,
          ),

          child: child!,
        );
      },
    );

    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  Widget _buildLoadingScreen() {
    return Scaffold(
      backgroundColor: Colors.grey[50],

      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,

          children: [
            Container(
              width: 80,

              height: 80,

              decoration: BoxDecoration(
                color: Colors.white,

                shape: BoxShape.circle,

                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withOpacity(0.2),

                    blurRadius: 20,

                    spreadRadius: 5,
                  ),
                ],
              ),

              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 3,

                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              ),
            ),

            SizedBox(height: 24),

            Text(
              'Chargement de votre profil...',

              style: TextStyle(
                fontSize: 16,

                color: AppColors.primaryDark,

                fontWeight: FontWeight.w600,

                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final fullName = '${_firstName.text} ${_lastName.text}'
        .trim()
        .replaceAll('-', '')
        .replaceAll('  ', ' ')
        .trim();

    final userInitial = fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U';
    final screenHeight = MediaQuery.of(context).size.height;
    final headerHeight = (screenHeight * 0.46).clamp(320.0, 460.0);

    return Container(
      height: headerHeight,

      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,

          end: Alignment.bottomCenter,

          colors: [Colors.black.withOpacity(0.7), Colors.transparent],
        ),

        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(30),

          bottomRight: Radius.circular(30),
        ),

        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.3),

            blurRadius: 20,

            spreadRadius: 2,

            offset: Offset(0, 5),
          ),
        ],
      ),

      child: Stack(
        fit: StackFit.expand,

        children: [
          // Image de couverture
          ClipRRect(
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(30),

              bottomRight: Radius.circular(30),
            ),

            child: _coverPath != null
                ? Image.file(File(_coverPath!), fit: BoxFit.cover)
                : (_coverUrl != null && _coverUrl!.isNotEmpty
                      ? Image.network(
                          _resolveAvatarUrl(_coverUrl!),

                          fit: BoxFit.cover,
                        )
                      : Image.asset(
                          'assets/icon/logo_white.png',

                          fit: BoxFit.cover,
                        )),
          ),

          // Overlay gradient
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,

                  end: Alignment.bottomCenter,

                  colors: [
                    Colors.black.withOpacity(0.5),

                    Colors.black.withOpacity(0.7),
                  ],
                ),
              ),
            ),
          ),

          // Bouton pour changer la couverture
          Positioned(
            top: 12,

            right: 16,

            child: SafeArea(
              child: GestureDetector(
                onTap: _pickCover,

                child: Container(
                  width: 42,

                  height: 42,

                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.35),

                    shape: BoxShape.circle,

                    border: Border.all(color: Colors.white, width: 2),

                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),

                        blurRadius: 8,

                        spreadRadius: 1,
                      ),
                    ],
                  ),

                  child: Icon(
                    Icons.photo_camera,

                    size: 20,

                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),

          // Avatar et informations
          Positioned(
            bottom: 0,

            left: 0,

            right: 0,

            child: Container(
              padding: EdgeInsets.all(24),

              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.bottomRight,

                    children: [
                      Container(
                        width: 120,

                        height: 120,

                        decoration: BoxDecoration(
                          shape: BoxShape.circle,

                          border: Border.all(color: Colors.white, width: 4),

                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.3),

                              blurRadius: 15,

                              spreadRadius: 2,
                            ),
                          ],
                        ),

                        child: CircleAvatar(
                          radius: 56,

                          backgroundColor: Colors.white,

                          backgroundImage: _avatarPath != null
                              ? FileImage(File(_avatarPath!))
                              : (_avatarUrl != null && _avatarUrl!.isNotEmpty
                                    ? NetworkImage(
                                            _resolveAvatarUrl(_avatarUrl!),
                                          )
                                          as ImageProvider
                                    : null),

                          child:
                              (_avatarPath == null &&
                                  (_avatarUrl == null || _avatarUrl!.isEmpty))
                              ? Text(
                                  userInitial,

                                  style: TextStyle(
                                    fontSize: 48,

                                    fontWeight: FontWeight.bold,

                                    color: AppColors.primary,
                                  ),
                                )
                              : null,
                        ),
                      ),

                      GestureDetector(
                        onTap: _pickAvatar,

                        child: Container(
                          width: 40,

                          height: 40,

                          decoration: BoxDecoration(
                            color: AppColors.primary,

                            shape: BoxShape.circle,

                            border: Border.all(color: Colors.white, width: 3),

                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.2),

                                blurRadius: 8,

                                spreadRadius: 1,
                              ),
                            ],
                          ),

                          child: Icon(
                            Icons.camera_alt,

                            size: 20,

                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: 16),

                  Text(
                    fullName.isEmpty ? 'Utilisateur LoveCheck' : fullName,

                    style: TextStyle(
                      fontSize: 24,

                      fontWeight: FontWeight.bold,

                      color: Colors.white,

                      letterSpacing: 0.5,

                      shadows: [
                        Shadow(
                          color: Colors.black26,

                          blurRadius: 8,

                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 8),

                  SizedBox(height: 12),

                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.9),

                      borderRadius: BorderRadius.circular(20),

                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.3),

                          blurRadius: 10,

                          spreadRadius: 1,
                        ),
                      ],
                    ),

                    child: Text(
                      _gender == 'female'
                          ? 'Femme${_age != null ? ' - $_age ans' : ''}'
                          : 'Homme${_age != null ? ' - $_age ans' : ''}',

                      style: TextStyle(
                        color: Colors.white,

                        fontSize: 14,

                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInterestSection() {
    final current = (_interestSelection ?? _interest)?.trim();
    final options = _buildInterestOptionsList();
    if (current != null && current.isNotEmpty && !options.contains(current)) {
      options.insert(0, current);
    }

    return Container(
      margin: EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
        border: Border.all(color: AppColors.bgLight.withOpacity(0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Centre d\'interet',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryDark,
            ),
          ),
          SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: (current != null && options.contains(current))
                ? current
                : null,
            items: options
                .map((opt) => DropdownMenuItem(value: opt, child: Text(opt)))
                .toList(),
            onChanged: (value) {
              setState(() {
                _interestSelection = value;
                if (value != 'Autres') {
                  _customInterestController.text = value ?? '';
                  _interest = value;
                }
              });
            },
            decoration: InputDecoration(
              hintText: 'Choisir un centre d\'interet',
              prefixIcon: Icon(
                Icons.interests_rounded,
                color: AppColors.primary,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: Colors.grey[300]!),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: Colors.grey[300]!),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: AppColors.primary, width: 2),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
          ),
          if ((_interestSelection ?? '') == 'Autres') ...[
            SizedBox(height: 12),
            _buildCustomInterestField(
              label: 'Votre centre d\'interet',
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              radius: 14,
            ),
          ],
          SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: (current == null || current.isEmpty)
                  ? null
                  : () async {
                      await _saveProfile();
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Enregistrer le centre d\'interet',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showInterestSectionDialog() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [_buildInterestSection()],
            ),
          ),
        );
      },
    );
    if (mounted) {
      await _loadProfile();
      setState(() {});
    }
  }

  // Menu déplacé vers HomeScreen (onglet Profil)

  Widget _buildInfoCard(Widget iconWidget, String label, String value) {
    return Container(
      margin: EdgeInsets.only(bottom: 12),

      padding: EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),

            blurRadius: 20,

            spreadRadius: 2,

            offset: Offset(0, 5),
          ),
        ],
      ),

      child: Row(
        children: [
          Container(
            width: 50,

            height: 50,

            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primary, AppColors.primaryDark],
              ),

              shape: BoxShape.circle,

              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.3),

                  blurRadius: 10,

                  spreadRadius: 1,
                ),
              ],
            ),

            child: iconWidget,
          ),

          SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  label,

                  style: TextStyle(
                    fontSize: 12,

                    color: Colors.grey[600],

                    fontWeight: FontWeight.w600,

                    letterSpacing: 0.5,
                  ),
                ),

                SizedBox(height: 4),

                Text(
                  value.isEmpty ? 'Non renseigné' : value,

                  style: TextStyle(
                    fontSize: 16,

                    fontWeight: FontWeight.w600,

                    color: Colors.black87,

                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Méthode pour construire les petites cartes d'information (centres d'intérêt)
  Widget _buildSmallInfoCard(IconData icon, String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            blurRadius: 10,
            spreadRadius: 1,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryDark],
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: Colors.white, size: 16),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            value.isEmpty ? 'Non défini' : value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ],
      ),
    );
  }

  Widget _buildStatsCard() {
    return Container(
      padding: EdgeInsets.all(24),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(20),

        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),

            blurRadius: 20,

            spreadRadius: 2,

            offset: Offset(0, 5),
          ),
        ],
      ),

      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,

        children: [
          _buildStatItem(Icons.favorite, '${_posts.length}', 'Publications'),

          _buildStatItem(Icons.people, '0', 'Abonnés'),

          _buildStatItem(Icons.person_add, '0', 'Abonnements'),
        ],
      ),
    );
  }

  Widget _buildStatItem(IconData icon, String value, String label) {
    return Column(
      children: [
        Container(
          width: 50,

          height: 50,

          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.1),

            shape: BoxShape.circle,
          ),

          child: Icon(icon, color: AppColors.primary, size: 24),
        ),

        SizedBox(height: 8),

        Text(
          value,

          style: TextStyle(
            fontSize: 20,

            fontWeight: FontWeight.bold,

            color: AppColors.primaryDark,
          ),
        ),

        Text(
          label,

          style: TextStyle(
            fontSize: 12,

            color: Colors.grey[600],

            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  void _navigateToPosts() {
    Navigator.push(
      context,

      MaterialPageRoute(builder: (_) => ProfilePostsScreen()),
    );
  }

  void _openProfileMenu() {
    showModalBottomSheet(
      context: context,

      backgroundColor: Colors.transparent,

      isScrollControlled: true,

      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),

          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Container(
                  padding: EdgeInsets.all(20),

                  child: Column(
                    children: [
                      Container(
                        width: 40,

                        height: 4,

                        decoration: BoxDecoration(
                          color: Colors.grey[300],

                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),

                      SizedBox(height: 20),

                      Text(
                        'Menu Profil',

                        style: TextStyle(
                          fontSize: 20,

                          fontWeight: FontWeight.bold,

                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.person, color: AppColors.primary),
                  ),

                  title: Text(
                    'À propos de moi',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text('Voir et modifier mes informations'),

                  onTap: () {
                    Navigator.pop(context);

                    _openEditProfile();
                  },
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.assignment, color: AppColors.primary),
                  ),

                  title: Text(
                    'Ma personnalite',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text('Voir votre resume et modifier'),

                  onTap: () {
                    Navigator.pop(context);

                    _openPersonality();
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.verified, color: Colors.blue),
                  ),
                  title: Text(
                    'Se verifier',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('Verifier votre profil'),
                  onTap: () {
                    Navigator.pop(context);
                    _openVerification();
                  },
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_library, color: AppColors.primary),
                  ),

                  title: Text(
                    'Mes publications',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  subtitle: Text('Voir et gérer vos posts'),

                  onTap: () {
                    Navigator.pop(context);

                    _navigateToPosts();
                  },
                ),

                SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openQuestionnaireChoice() async {
    try {
      await UserService.setProfileMode('admin');
    } catch (_) {}

    if (!mounted) return;

    final targetId = _userId?.toString();
    debugPrint(
      '[ProfileScreen] Opening questionnaire for targetUserId: $targetId',
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserQuestionsFormScreen(targetUserId: targetId),
      ),
    );
  }

  Future<void> _openPersonality() async {
    bool completed = _profile['profile_completed'] == true;
    try {
      final profile = await AuthService.getProfile();
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        _profile = {..._profile, ...data};
        completed = data['profile_completed'] == true;
      }
    } catch (_) {}

    List<Map<String, dynamic>> answers = [];
    try {
      answers = await UserService.getProfileAnswers();
    } catch (_) {}

    if (!mounted) return;

    final hasLocal = await _hasLocalPersonalitySaved();
    if (!completed && !hasLocal && answers.isEmpty) {
      _openQuestionnaireChoice();
      return;
    }

    final avatar =
        (_profile['profile_image_url'] ?? _profile['profile_image'])
            ?.toString() ??
        _avatarUrl;
    final firstName = _firstName.text.trim();
    final lastName = _lastName.text.trim();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PersonalitySummaryScreen(
          avatarUrl: avatar,
          firstName: firstName,
          lastName: lastName,
        ),
      ),
    );
  }

  Future<void> _openVerification() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BinanceVerificationScreen()),
    );
    // Rafraîchir les données de vérification si succès
    if (result == true && mounted) {
      await _loadProfile();
    }
  }

  Future<bool> _hasLocalPersonalitySaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = _userId ?? await ApiService.getUserId();
      if (id != null && prefs.getBool('profile_answers_saved_$id') == true) {
        return true;
      }
      final data = await ApiService.getUserData();
      final uid = data?['uid']?.toString();
      if (uid != null && uid.isNotEmpty) {
        return prefs.getBool('profile_answers_saved_$uid') == true;
      }
    } catch (_) {}
    return false;
  }

  void _openEditProfile() {
    showModalBottomSheet(
      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (context) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.85,

          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),

          child: Column(
            children: [
              Container(
                padding: EdgeInsets.all(20),

                decoration: BoxDecoration(
                  color: Colors.white,

                  borderRadius: BorderRadius.vertical(top: Radius.circular(30)),

                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),

                      blurRadius: 10,

                      spreadRadius: 2,
                    ),
                  ],
                ),

                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,

                  children: [
                    IconButton(
                      icon: Icon(Icons.close),

                      onPressed: () => Navigator.pop(context),
                    ),

                    Text(
                      'Modifier le profil',

                      style: TextStyle(
                        fontSize: 18,

                        fontWeight: FontWeight.bold,

                        color: AppColors.primaryDark,
                      ),
                    ),

                    SizedBox(width: 48),
                  ],
                ),
              ),

              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(20),

                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _buildFormField(
                          controller: _firstName,

                          label: 'Prénom',

                          icon: Icons.person,
                        ),

                        SizedBox(height: 16),

                        _buildFormField(
                          controller: _lastName,

                          label: 'Nom',

                          icon: Icons.person_outline,
                        ),

                        SizedBox(height: 16),

                        _buildGenderField(),

                        SizedBox(height: 16),

                        _buildInterestDropdownField(),

                        SizedBox(height: 16),

                        if ((_interestSelection ?? '') == 'Autres') ...[
                          _buildCustomInterestField(
                            label: 'Votre centre d\'interet',
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            radius: 15,
                          ),
                          SizedBox(height: 16),
                        ],

                        _buildDateField(),

                        SizedBox(height: 16),

                        _buildFormField(
                          controller: _careerController,
                          label: 'Carrière / Métier',
                          icon: Icons.work_outline,
                          onChanged: (value) => _career = value.trim(),
                        ),

                        SizedBox(height: 16),

                        _buildFormField(
                          controller: _religionController,
                          label: 'Religion',
                          icon: Icons.church,
                          onChanged: (value) => _religion = value.trim(),
                        ),

                        SizedBox(height: 16),

                        _buildFormField(
                          controller: _ethnieController,
                          label: 'Ethnie / Village',
                          icon: Icons.location_on_outlined,
                          onChanged: (value) => _ethnie = value.trim(),
                        ),

                        SizedBox(height: 32),

                        SizedBox(
                          width: double.infinity,

                          child: ElevatedButton(
                            onPressed: () async {
                              await _saveProfile();

                              if (mounted) Navigator.pop(context);
                            },

                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,

                              foregroundColor: Colors.white,

                              padding: EdgeInsets.symmetric(vertical: 16),

                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),

                              elevation: 4,
                            ),

                            child: Text(
                              'Enregistrer les modifications',

                              style: TextStyle(
                                fontSize: 16,

                                fontWeight: FontWeight.bold,

                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFormField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool enabled = true,
    TextInputType keyboardType = TextInputType.text,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: keyboardType,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,

        labelStyle: TextStyle(
          color: Colors.grey[600],

          fontWeight: FontWeight.w500,
        ),

        prefixIcon: Icon(icon, color: AppColors.primary),

        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),

          borderSide: BorderSide(color: Colors.grey[300]!),
        ),

        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),

          borderSide: BorderSide(color: Colors.grey[300]!),
        ),

        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),

          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),

        filled: true,

        fillColor: enabled ? Colors.white : Colors.grey[100],

        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
    );
  }

  Widget _buildGenderField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 8, left: 4),

          child: Text(
            'Genre',

            style: TextStyle(
              fontSize: 14,

              fontWeight: FontWeight.w600,

              color: Colors.grey,
            ),
          ),
        ),

        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),

                  child: Text('Femme', style: TextStyle(fontSize: 15)),
                ),

                selected: _gender == 'female',

                selectedColor: AppColors.primary,

                backgroundColor: Colors.grey[100],

                labelStyle: TextStyle(
                  color: _gender == 'female' ? Colors.white : Colors.black87,

                  fontWeight: FontWeight.w600,
                ),

                onSelected: (selected) {
                  if (selected) {
                    setState(() {
                      _gender = 'female';
                    });
                  }
                },
              ),
            ),

            SizedBox(width: 12),

            Expanded(
              child: ChoiceChip(
                label: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),

                  child: Text('Homme', style: TextStyle(fontSize: 15)),
                ),

                selected: _gender == 'male',

                selectedColor: AppColors.primary,

                backgroundColor: Colors.grey[100],

                labelStyle: TextStyle(
                  color: _gender == 'male' ? Colors.white : Colors.black87,

                  fontWeight: FontWeight.w600,
                ),

                onSelected: (selected) {
                  if (selected) {
                    setState(() {
                      _gender = 'male';
                    });
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInterestDropdownField() {
    final current = (_interestSelection ?? _interest)?.trim();
    final options = _buildInterestOptionsList();
    if (current != null && current.isNotEmpty && !options.contains(current)) {
      options.insert(0, current);
    }
    return DropdownButtonFormField<String>(
      value: (current != null && options.contains(current)) ? current : null,
      items: options
          .map((opt) => DropdownMenuItem(value: opt, child: Text(opt)))
          .toList(),
      onChanged: (value) {
        setState(() {
          _interestSelection = value;
          if (value != 'Autres') {
            _customInterestController.text = value ?? '';
            _interest = value;
          }
        });
      },
      decoration: InputDecoration(
        labelText: 'Centre d\'interet',
        labelStyle: TextStyle(
          color: Colors.grey[600],
          fontWeight: FontWeight.w500,
        ),
        prefixIcon: Icon(Icons.interests_rounded, color: AppColors.primary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
    );
  }

  List<String> _buildInterestOptionsList() {
    final rawOptions = [
      ..._interestOptions,
      ..._customInterestOptions,
      'Autres',
    ];
    final options = <String>[];
    final seen = <String>{};
    for (final opt in rawOptions) {
      final trimmed = opt.trim();
      if (trimmed.isEmpty) continue;
      final key = trimmed.toLowerCase();
      if (seen.add(key)) {
        options.add(trimmed);
      }
    }
    return options;
  }

  Widget _buildCustomInterestField({
    required String label,
    required EdgeInsetsGeometry padding,
    required double radius,
  }) {
    return TextField(
      controller: _customInterestController,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(Icons.edit_outlined, color: AppColors.primary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: padding,
      ),
    );
  }

  Widget _buildDateField() {
    final formattedDate = _selectedDate != null
        ? '${_selectedDate!.day}/${_selectedDate!.month}/${_selectedDate!.year}'
        : _birthDate != null
        ? _birthDate!
        : 'Non défini';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 8, left: 4),

          child: Text(
            'Date de naissance',

            style: TextStyle(
              fontSize: 14,

              fontWeight: FontWeight.w600,

              color: Colors.grey,
            ),
          ),
        ),

        GestureDetector(
          onTap: () => _selectDate(context),

          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),

            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),

              border: Border.all(color: Colors.grey[300]!),

              color: Colors.white,
            ),

            child: Row(
              children: [
                _buildPinkCircleAssetIcon(
                  'assets/icon/HBD.png',
                  circleSize: 34,
                  iconSize: 18,
                ),

                SizedBox(width: 12),

                Expanded(
                  child: Text(
                    formattedDate,

                    style: TextStyle(
                      fontSize: 16,

                      color: Colors.black87,

                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

                Icon(Icons.calendar_today, color: Colors.grey[400]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPinkCircleAssetIcon(
    String assetPath, {
    double circleSize = 32,
    double iconSize = 18,
  }) {
    final normalized = _normalizeGender(_gender);
    final circleColor = normalized == 'male'
        ? const Color(0xFF1565C0)
        : const Color(0xFFE91E63);

    return Container(
      width: circleSize,
      height: circleSize,
      decoration: BoxDecoration(color: circleColor, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Image.asset(
        assetPath,
        width: iconSize,
        height: iconSize,
        color: Colors.white,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder: (_, __, ___) => Icon(
          Icons.image_not_supported,
          color: Colors.white,
          size: iconSize,
        ),
      ),
    );
  }

  String _normalizeGender(String? value) {
    if (value == null) return 'female';
    final v = value.toLowerCase().trim();
    if (v.startsWith('m') || v.contains('homme') || v.contains('mascul')) {
      return 'male';
    }
    return 'female';
  }

  void _showLogoutConfirmation() {
    showDialog(
      context: context,

      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: Row(
          children: [
            Icon(Icons.logout, color: AppColors.primary, size: 28),

            SizedBox(width: 12),

            Text(
              'Déconnexion',

              style: TextStyle(
                fontWeight: FontWeight.bold,

                color: AppColors.primaryDark,
              ),
            ),
          ],
        ),

        content: Text(
          'Êtes-vous sûr de vouloir vous déconnecter ?',

          style: TextStyle(fontSize: 15),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),

            child: Text('Annuler', style: TextStyle(color: Colors.grey)),
          ),

          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);

              await AuthService.logout();

              if (mounted) {
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/',

                  (route) => false,
                );
              }
            },

            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,

              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            child: Text('Déconnexion'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAvatar() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,

      backgroundColor: Colors.transparent,

      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),

          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Container(
                  padding: EdgeInsets.all(20),

                  child: Container(
                    width: 40,

                    height: 4,

                    decoration: BoxDecoration(
                      color: Colors.grey[300],

                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_library, color: AppColors.primary),
                  ),

                  title: Text(
                    'Choisir depuis la galerie',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_camera, color: AppColors.primary),
                  ),

                  title: Text(
                    'Prendre une photo',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),

                SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );

    if (source == null) return;

    final XFile? file = await _imagePicker.pickImage(
      source: source,

      imageQuality: 75,

      maxWidth: 720,
    );

    if (file == null) return;

    if (!mounted) return;

    setState(() {
      _avatarPath = file.path;
    });

    try {
      final updated = await UserService.uploadProfileImage(file.path);

      if (!mounted) return;

      final newUrl = (updated['profile_image_url'] ?? updated['profile_image'])
          ?.toString();

      if (newUrl != null && newUrl.isNotEmpty) {
        setState(() {
          _avatarUrl = newUrl;
        });

        await _saveAvatarUrl(newUrl);
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Échec upload photo profil: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
  }

  Future<void> _pickCover() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,

      backgroundColor: Colors.transparent,

      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),

          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Container(
                  padding: EdgeInsets.all(20),

                  child: Container(
                    width: 40,

                    height: 4,

                    decoration: BoxDecoration(
                      color: Colors.grey[300],

                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_library, color: AppColors.primary),
                  ),

                  title: Text(
                    'Choisir depuis la galerie',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_camera, color: AppColors.primary),
                  ),

                  title: Text(
                    'Prendre une photo',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),

                SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );

    if (source == null) return;

    final XFile? file = await _imagePicker.pickImage(
      source: source,

      imageQuality: 75,

      maxWidth: 1280,
    );

    if (file == null) return;

    if (!mounted) return;

    setState(() {
      _coverPath = file.path;
    });

    try {
      final updated = await UserService.uploadCoverImage(file.path);

      if (!mounted) return;

      setState(() {
        _coverUrl = (updated['cover_image_url'] ?? updated['cover_image'])
            ?.toString();
        if (_coverUrl != null && _coverUrl!.isNotEmpty) {
          _coverPath = null;
        }
      });
      if (_coverUrl != null && _coverUrl!.isNotEmpty) {
        await _saveCoverUrl(_coverUrl!);
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Échec upload couverture: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
  }

  Future<void> _openCreatePost() async {
    final choice = await showModalBottomSheet<String>(
      context: context,

      backgroundColor: Colors.transparent,

      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,

            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),

          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Container(
                  padding: EdgeInsets.all(20),

                  child: Container(
                    width: 40,

                    height: 4,

                    decoration: BoxDecoration(
                      color: Colors.grey[300],

                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_library, color: AppColors.primary),
                  ),

                  title: Text(
                    'Photo depuis la galerie',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, 'image_gallery'),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.photo_camera, color: AppColors.primary),
                  ),

                  title: Text(
                    'Prendre une photo',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, 'image_camera'),
                ),

                ListTile(
                  leading: Container(
                    padding: EdgeInsets.all(8),

                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),

                      shape: BoxShape.circle,
                    ),

                    child: Icon(Icons.video_library, color: AppColors.primary),
                  ),

                  title: Text(
                    'Vidéo depuis la galerie',

                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),

                  onTap: () => Navigator.pop(context, 'video_gallery'),
                ),

                SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );

    if (choice == null) return;

    XFile? file;

    String mediaType = 'image';

    if (choice == 'image_gallery') {
      file = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 75,
        maxWidth: 1280,
      );
    } else if (choice == 'image_camera') {
      file = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1280,
      );
    } else if (choice == 'video_gallery') {
      mediaType = 'video';

      file = await _imagePicker.pickVideo(source: ImageSource.gallery);
    }

    if (file == null) return;

    final captionController = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,

      builder: (_) => AlertDialog(
        title: Text(
          'Ajouter une légende',

          style: TextStyle(color: AppColors.primaryDark),
        ),

        content: TextField(
          controller: captionController,

          decoration: InputDecoration(
            hintText: 'Dites quelque chose...',

            hintStyle: TextStyle(color: Colors.grey),

            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary),
            ),
          ),

          maxLines: 3,
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),

            child: Text('Annuler', style: TextStyle(color: Colors.grey)),
          ),

          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),

            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),

            child: Text('Publier'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await UserService.createPost(
        filePath: file.path,

        mediaType: mediaType,

        caption: captionController.text.trim(),
      );

      if (!mounted) return;

      await _loadMyPosts();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Publication ajoutée avec succès'),

          backgroundColor: AppColors.primary,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur: $e'),

          backgroundColor: Colors.red,

          behavior: SnackBarBehavior.floating,

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
  }

  String _resolveAvatarUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    final rel = url.startsWith('/') ? url.substring(1) : url;

    return Endpoints.mediaProxy(rel);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _buildLoadingScreen();
    }

    return Scaffold(
      backgroundColor: Colors.grey[50],
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: BouncingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(),
                    Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(height: 12),
                          Text(
                            'INFORMATIONS PERSONNELLES',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryDark,
                              letterSpacing: 1,
                            ),
                          ),
                          SizedBox(height: 4),
                          _buildInfoCard(
                            _buildPinkCircleAssetIcon(
                              'assets/icon/HBD.png',
                              circleSize: 50,
                              iconSize: 24,
                            ),
                            'Date de naissance',
                            _birthDate ?? 'Non renseigne',
                          ),
                          // Trois cartes horizontales pour les centres d'intérêt
                          if (_career != null ||
                              _religion != null ||
                              _ethnie != null) ...[
                            SizedBox(height: 16),
                            Row(
                              children: [
                                if (_career != null && _career!.isNotEmpty)
                                  Expanded(
                                    child: _buildSmallInfoCard(
                                      Icons.work_outline,
                                      'Carrière',
                                      _career!,
                                    ),
                                  ),
                                if (_career != null &&
                                    _career!.isNotEmpty &&
                                    (_religion != null || _ethnie != null))
                                  SizedBox(width: 8),
                                if (_religion != null && _religion!.isNotEmpty)
                                  Expanded(
                                    child: _buildSmallInfoCard(
                                      Icons.church,
                                      'Religion',
                                      _religion!,
                                    ),
                                  ),
                                if (_religion != null &&
                                    _religion!.isNotEmpty &&
                                    _ethnie != null &&
                                    _ethnie!.isNotEmpty)
                                  SizedBox(width: 8),
                                if (_ethnie != null && _ethnie!.isNotEmpty)
                                  Expanded(
                                    child: _buildSmallInfoCard(
                                      Icons.location_on_outlined,
                                      'Ethnie/Village',
                                      _ethnie!,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: 16),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _firstName.dispose();

    _lastName.dispose();

    _phone.dispose();

    _email.dispose();

    _customInterestController.dispose();

    _careerController.dispose();

    _religionController.dispose();

    _ethnieController.dispose();

    super.dispose();
  }
}

class _VideoPlayerTile extends StatefulWidget {
  final String url;

  _VideoPlayerTile({required this.url});

  @override
  State<_VideoPlayerTile> createState() => _VideoPlayerTileState();
}

class _VideoPlayerTileState extends State<_VideoPlayerTile> {
  late final VideoPlayerController _controller;

  @override
  void initState() {
    super.initState();

    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.value.isInitialized) {
      return Container(
        height: 200,

        color: Colors.grey[100],

        child: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: _controller.value.aspectRatio,

      child: Stack(
        alignment: Alignment.center,

        children: [
          VideoPlayer(_controller),

          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,

                end: Alignment.bottomCenter,

                colors: [Colors.transparent, Colors.black.withOpacity(0.3)],
              ),
            ),
          ),

          IconButton(
            icon: Container(
              padding: EdgeInsets.all(12),

              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.9),

                shape: BoxShape.circle,
              ),

              child: Icon(
                _controller.value.isPlaying ? Icons.pause : Icons.play_arrow,

                color: AppColors.primary,

                size: 32,
              ),
            ),

            onPressed: () {
              setState(() {
                if (_controller.value.isPlaying) {
                  _controller.pause();
                } else {
                  _controller.play();
                }
              });
            },
          ),
        ],
      ),
    );
  }
}

enum _LivenessAction { blink, smile, mouth, turnLeft, turnRight }

class ProfileVerificationScreen extends StatefulWidget {
  ProfileVerificationScreen({super.key});

  @override
  State<ProfileVerificationScreen> createState() =>
      _ProfileVerificationScreenState();
}

class _ProfileVerificationScreenState extends State<ProfileVerificationScreen> {
  CameraController? _controller;
  FaceDetector? _faceDetector;
  bool _initializing = true;
  bool _processing = false;
  bool _streaming = false;
  bool _uploading = false;
  DateTime? _lastAnalysisAt;
  Size? _lastImageSize;
  String? _selfiePath;
  String? _livenessPath;
  String _status = 'Prenez un selfie clair de votre visage.';
  List<_LivenessAction> _actions = [];
  int _actionIndex = 0;
  int _actionStreak = 0;
  bool _singleFace = true;
  bool _verified = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _stopStream();
    _controller?.dispose();
    _faceDetector?.close();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await _controller!.initialize();
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          enableContours: true,
          enableLandmarks: true,
          enableClassification: true,
          enableTracking: true,
          performanceMode: FaceDetectorMode.accurate,
        ),
      );
    } catch (e) {
      _status = 'Impossible d\'ouvrir la camera: $e';
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  List<_LivenessAction> _buildActions() {
    final base = [
      _LivenessAction.blink,
      _LivenessAction.smile,
      _LivenessAction.mouth,
      _LivenessAction.turnLeft,
      _LivenessAction.turnRight,
    ];
    base.shuffle(Random());
    return base.take(3).toList();
  }

  Future<void> _captureSelfie() async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    try {
      final file = await _controller!.takePicture();
      _selfiePath = file.path;
      _actions = _buildActions();
      _actionIndex = 0;
      _status = _actionLabel(_actions[_actionIndex]);
      setState(() {});
      await _startStream();
    } catch (e) {
      setState(() => _status = 'Erreur selfie: $e');
    }
  }

  Future<void> _startStream() async {
    if (_controller == null || _streaming) return;
    _streaming = true;
    await _controller!.startImageStream(_processCameraImage);
  }

  Future<void> _stopStream() async {
    if (_controller == null || !_streaming) return;
    await _controller!.stopImageStream();
    _streaming = false;
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_processing || _faceDetector == null || _verified) return;
    _processing = true;
    try {
      final now = DateTime.now();
      if (_lastAnalysisAt != null &&
          now.difference(_lastAnalysisAt!) <
              const Duration(milliseconds: 250)) {
        return;
      }
      _lastAnalysisAt = now;
      _lastImageSize = Size(image.width.toDouble(), image.height.toDouble());
      final input = _inputImageFromCameraImage(image, _controller!);
      final faces = await _faceDetector!.processImage(input);

      if (faces.isEmpty) {
        _actionStreak = 0;
        if (mounted && !_status.startsWith('Aucun visage')) {
          setState(() {
            _status = 'Aucun visage detecte. Approchez-vous de la camera.';
          });
        }
        return;
      }

      if (faces.length != 1) {
        _singleFace = false;
        _actionStreak = 0;
        if (mounted) {
          setState(() {
            _status = 'Assurez-vous qu\'un seul visage est visible.';
          });
        }
        return;
      }
      _singleFace = true;
      if (mounted && _status.startsWith('Assurez-vous')) {
        setState(() {
          _status = _actionLabel(_actions[_actionIndex]);
        });
      }
      final face = faces.first;

      final current = _actions[_actionIndex];
      final ok = _checkAction(face, current);
      if (ok) {
        _actionStreak += 1;
        if (_actionStreak >= 2) {
          _actionStreak = 0;
          if (_actionIndex < _actions.length - 1) {
            _actionIndex += 1;
            if (mounted) {
              setState(() {
                _status = _actionLabel(_actions[_actionIndex]);
              });
            }
          } else {
            await _stopStream();
            await _captureLivenessAndUpload();
          }
        }
      } else {
        _actionStreak = 0;
      }
    } catch (_) {
      // ignore frame errors
    } finally {
      _processing = false;
    }
  }

  Future<void> _captureLivenessAndUpload() async {
    if (_controller == null) return;
    try {
      setState(() => _uploading = true);
      final file = await _controller!.takePicture();
      _livenessPath = file.path;
      final actionLabels = _actions.map(_actionLabel).toList();
      await UserService.verifyProfile(
        selfiePath: _selfiePath!,
        livenessPath: _livenessPath!,
        actions: actionLabels,
      );
      if (mounted) {
        setState(() {
          _verified = true;
          _status = 'Verification reussie. Profil verifie.';
          _uploading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'Erreur verification: $e';
          _uploading = false;
        });
      }
    }
  }

  bool _checkAction(Face face, _LivenessAction action) {
    switch (action) {
      case _LivenessAction.blink:
        final l = face.leftEyeOpenProbability ?? 1.0;
        final r = face.rightEyeOpenProbability ?? 1.0;
        return l < 0.2 && r < 0.2;
      case _LivenessAction.smile:
        final s = face.smilingProbability ?? 0.0;
        return s > 0.6;
      case _LivenessAction.mouth:
        final upper = face.contours[FaceContourType.upperLipBottom];
        final lower = face.contours[FaceContourType.lowerLipTop];
        if (upper == null || lower == null) return false;
        final upperAvg =
            upper.points.map((p) => p.y).reduce((a, b) => a + b) /
            max(upper.points.length, 1);
        final lowerAvg =
            lower.points.map((p) => p.y).reduce((a, b) => a + b) /
            max(lower.points.length, 1);
        final gap = (lowerAvg - upperAvg).abs();
        return gap > (face.boundingBox.height * 0.12);
      case _LivenessAction.turnLeft:
        final yaw = _normalizedYaw(face);
        return yaw < -8;
      case _LivenessAction.turnRight:
        final yaw = _normalizedYaw(face);
        return yaw > 8;
    }
  }

  double _normalizedYaw(Face face) {
    double yaw = (face.headEulerAngleY ?? 0).toDouble();
    if (yaw.abs() < 0.001) {
      final inferred = _inferYawFromBox(face);
      if (inferred != null) yaw = inferred;
    }
    if (_controller?.description.lensDirection == CameraLensDirection.front) {
      yaw = -yaw;
    }
    return yaw;
  }

  double? _inferYawFromBox(Face face) {
    final size = _lastImageSize;
    if (size == null) return null;
    final centerX = face.boundingBox.center.dx;
    final mid = size.width / 2;
    final ratio = (centerX - mid) / size.width;
    if (ratio.abs() < 0.04) return 0;
    return ratio * 90;
  }

  String _actionLabel(_LivenessAction action) {
    switch (action) {
      case _LivenessAction.blink:
        return 'Fermez les yeux';
      case _LivenessAction.smile:
        return 'Souriez';
      case _LivenessAction.mouth:
        return 'Ouvrez la bouche';
      case _LivenessAction.turnLeft:
        return 'Tournez la tete a gauche';
      case _LivenessAction.turnRight:
        return 'Tournez la tete a droite';
    }
  }

  InputImage _inputImageFromCameraImage(
    CameraImage image,
    CameraController controller,
  ) {
    final rotation =
        InputImageRotationValue.fromRawValue(
          controller.description.sensorOrientation,
        ) ??
        InputImageRotation.rotation0deg;
    final nv21 = _yuv420ToNv21(image);
    final metadata = InputImageMetadata(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      rotation: rotation,
      format: InputImageFormat.nv21,
      bytesPerRow: image.width,
    );

    return InputImage.fromBytes(bytes: nv21, metadata: metadata);
  }

  Uint8List _yuv420ToNv21(CameraImage image) {
    final int width = image.width;
    final int height = image.height;
    final int ySize = width * height;
    final int uvSize = ySize ~/ 2;
    final Uint8List out = Uint8List(ySize + uvSize);

    final Plane yPlane = image.planes[0];
    final Plane uPlane = image.planes[1];
    final Plane vPlane = image.planes[2];

    int outputOffset = 0;
    final int yRowStride = yPlane.bytesPerRow;
    final int yPixelStride = yPlane.bytesPerPixel ?? 1;

    for (int row = 0; row < height; row++) {
      int yRowOffset = row * yRowStride;
      for (int col = 0; col < width; col++) {
        out[outputOffset++] = yPlane.bytes[yRowOffset + col * yPixelStride];
      }
    }

    final int uvRowStride = uPlane.bytesPerRow;
    final int uvPixelStride = uPlane.bytesPerPixel ?? 2;
    final int uvHeight = height ~/ 2;
    final int uvWidth = width ~/ 2;

    for (int row = 0; row < uvHeight; row++) {
      int uRowOffset = row * uvRowStride;
      int vRowOffset = row * vPlane.bytesPerRow;
      for (int col = 0; col < uvWidth; col++) {
        final int uIndex = uRowOffset + col * uvPixelStride;
        final int vIndex = vRowOffset + col * vPlane.bytesPerPixel!;
        out[outputOffset++] = vPlane.bytes[vIndex];
        out[outputOffset++] = uPlane.bytes[uIndex];
      }
    }

    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Verifier profil'),
        backgroundColor: AppColors.primary,
      ),
      body: _initializing
          ? Center(child: CircularProgressIndicator())
          : _controller == null || !_controller!.value.isInitialized
          ? Center(child: Text(_status))
          : Stack(
              children: [
                Positioned.fill(child: CameraPreview(_controller!)),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 20,
                  child: Container(
                    margin: EdgeInsets.symmetric(horizontal: 16),
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _status,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ),
                if (_selfiePath == null && !_uploading)
                  Positioned(
                    bottom: 32,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ElevatedButton.icon(
                        onPressed: _captureSelfie,
                        icon: Icon(Icons.camera_alt),
                        label: Text('Prendre selfie'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_uploading)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black54,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Verification en cours...',
                              style: TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_verified)
                  Positioned(
                    bottom: 24,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                        ),
                        child: Text('Terminer'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class PersonalitySummaryScreen extends StatefulWidget {
  final String? avatarUrl;
  final String firstName;
  final String lastName;

  PersonalitySummaryScreen({
    super.key,
    required this.avatarUrl,
    required this.firstName,
    required this.lastName,
  });

  @override
  State<PersonalitySummaryScreen> createState() =>
      _PersonalitySummaryScreenState();
}

class _PersonalitySummaryScreenState extends State<PersonalitySummaryScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _answers = [];
  String _summary = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final questionnaire = await UserService.getProfileQuestionnaire();
      var answers = await UserService.getProfileAnswers();
      if (answers.isEmpty) {
        answers = await _loadCachedAnswers();
      }
      if (!mounted) return;
      final summary = _buildSummary(questionnaire, answers);
      setState(() {
        _answers = answers;
        _summary = summary;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String _buildSummary(
    Questionnaire questionnaire,
    List<Map<String, dynamic>> answers,
  ) {
    if (answers.isEmpty) {
      return 'Vous n\'avez pas encore de reponses enregistrees.';
    }

    final psych = _buildPsychologicalSummary(questionnaire, answers);
    if (psych.isNotEmpty) return psych;
    return _buildBasicSummary(questionnaire, answers);
  }

  String _buildBasicSummary(
    Questionnaire questionnaire,
    List<Map<String, dynamic>> answers,
  ) {
    final qById = <String, Question>{
      for (final q in questionnaire.questions ?? <Question>[]) q.id: q,
    };

    final items = <String>[];
    for (final a in answers) {
      final qid = a['question']?.toString();
      if (qid == null || qid.isEmpty) continue;
      final q = qById[qid];
      if (q == null) continue;

      final choiceId = a['choice']?.toString();
      String response = '';
      if (choiceId != null && choiceId.isNotEmpty) {
        final choices = q.choices ?? <Choice>[];
        for (final c in choices) {
          if (c.id == choiceId) {
            response = c.text;
            break;
          }
        }
      }
      if (response.isEmpty) {
        response = (a['answer_text'] ?? '').toString();
      }
      if (response.isEmpty) continue;

      final questionText = q.text.trim();
      items.add('$questionText : $response');
      if (items.length >= 4) break;
    }

    if (items.isEmpty) {
      return 'Nous avons besoin de plus de reponses pour generer un resume. Repondez au questionnaire pour obtenir une analyse personalisee.';
    }

    final paragraph = items.join('. ');
    return 'Voici un apercu de votre personalite. $paragraph.';
  }

  String _buildPsychologicalSummary(
    Questionnaire questionnaire,
    List<Map<String, dynamic>> answers,
  ) {
    final qById = <String, Question>{
      for (final q in questionnaire.questions ?? <Question>[]) q.id: q,
    };

    final scores = <String, double>{
      'extraversion': 0,
      'stability': 0,
      'openness': 0,
      'agreeableness': 0,
    };

    for (final a in answers) {
      final qid = a['question']?.toString();
      if (qid == null || qid.isEmpty) continue;
      final q = qById[qid];
      if (q == null) continue;

      final choiceId = a['choice']?.toString();
      int? choiceValue;
      String response = '';
      if (choiceId != null && choiceId.isNotEmpty) {
        final choices = q.choices ?? <Choice>[];
        for (final c in choices) {
          if (c.id == choiceId) {
            response = c.text;
            choiceValue = c.value;
            break;
          }
        }
      }
      if (response.isEmpty) {
        response = (a['answer_text'] ?? '').toString();
      }

      final context = '${q.text} $response'.toLowerCase();
      final intensity = _normalizedAnswerValue(choiceValue, response);

      _applyTraitScore(
        scores,
        'extraversion',
        context,
        intensity,
        const [
          'social',
          'sociable',
          'amis',
          'sortir',
          'fete',
          'groupe',
          'rencontr',
          'energie',
        ],
        const ['seul', 'solitude', 'reserve', 'introvert', 'timide', 'calme'],
      );

      _applyTraitScore(
        scores,
        'stability',
        context,
        intensity,
        const ['calme', 'seren', 'tranquill', 'stable', 'patient', 'equilibre'],
        const [
          'stress',
          'anx',
          'inquiet',
          'angoisse',
          'peur',
          'tendu',
          'colere',
        ],
      );

      _applyTraitScore(
        scores,
        'openness',
        context,
        intensity,
        const [
          'curieux',
          'curieuse',
          'nouveau',
          'nouvelle',
          'decouverte',
          'aventure',
          'creativ',
          'imagin',
          'change',
        ],
        const ['routine', 'habitude', 'tradition', 'stabilite', 'previsible'],
      );

      _applyTraitScore(
        scores,
        'agreeableness',
        context,
        intensity,
        const [
          'empath',
          'bienveillant',
          'gentil',
          'aider',
          'cooper',
          'compassion',
          'respect',
        ],
        const ['conflit', 'critique', 'exigeant', 'rival', 'froid'],
      );
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    final top = ranked.where((e) => e.value.abs() >= 1).take(2).toList();
    if (top.isEmpty) return '';

    final parts = <String>[];
    for (final t in top) {
      final sentence = _traitSentence(t.key, t.value);
      if (sentence.isNotEmpty) parts.add(sentence);
    }

    if (parts.isEmpty) return '';

    return '${parts.join(' ')} Ce resume est base sur vos reponses et peut evoluer.';
  }

  double _normalizedAnswerValue(int? choiceValue, String response) {
    if (choiceValue != null && choiceValue != 0) {
      if (choiceValue >= 1 && choiceValue <= 5) {
        return (choiceValue - 3).toDouble();
      }
      return choiceValue > 0 ? 1.5 : -1.5;
    }

    final r = response.toLowerCase();
    if (r.contains('toujours') || r.contains('souvent')) return 2.0;
    if (r.contains('parfois')) return 1.0;
    if (r.contains('rarement') || r.contains('jamais')) return -1.0;
    return 1.0;
  }

  void _applyTraitScore(
    Map<String, double> scores,
    String trait,
    String context,
    double intensity,
    List<String> positive,
    List<String> negative,
  ) {
    bool pos = false;
    bool neg = false;
    for (final k in positive) {
      if (context.contains(k)) {
        pos = true;
        break;
      }
    }
    for (final k in negative) {
      if (context.contains(k)) {
        neg = true;
        break;
      }
    }
    if (!pos && !neg) return;
    final sign = neg && !pos ? -1 : 1;
    scores[trait] = (scores[trait] ?? 0) + (sign * intensity);
  }

  String _traitSentence(String trait, double score) {
    if (trait == 'extraversion') {
      if (score >= 1.5) {
        return 'Vous semblez plutot extraverti(e), a l\'aise dans les echanges et le contact social.';
      }
      if (score <= -1.5) {
        return 'Vous paraissez plutot reserve(e) et appreciez les moments calmes ou un cercle proche.';
      }
    }
    if (trait == 'stability') {
      if (score >= 1.5) {
        return 'Vous donnez l\'impression d\'etre emotionnellement stable et de bien gerer le stress.';
      }
      if (score <= -1.5) {
        return 'Vous semblez sensible au stress, avec un besoin de securite et de reassurance.';
      }
    }
    if (trait == 'openness') {
      if (score >= 1.5) {
        return 'Vous paraissez curieux(se) et ouvert(e) aux nouvelles experiences.';
      }
      if (score <= -1.5) {
        return 'Vous semblez prefere la stabilite et les habitudes rassurantes.';
      }
    }
    if (trait == 'agreeableness') {
      if (score >= 1.5) {
        return 'Vous paraissez bienveillant(e) et empathique dans vos relations.';
      }
      if (score <= -1.5) {
        return 'Vous semblez direct(e) et exigeant(e), avec des attentes claires.';
      }
    }
    return '';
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

  Future<List<Map<String, dynamic>>> _loadCachedAnswers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = await ApiService.getUserId();
      final data = await ApiService.getUserData();
      final uid = data?['uid']?.toString();
      final keys = <String>[];
      if (uid != null && uid.isNotEmpty) {
        keys.add('profile_answers_$uid');
      }
      if (id != null) {
        keys.add('profile_answers_$id');
      }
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

  Future<void> _openEditor() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserQuestionsFormScreen()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.firstName} ${widget.lastName}'.trim().isNotEmpty
        ? '${widget.firstName} ${widget.lastName}'.trim()
        : 'Mon profil';
    final avatarUrl = _resolveAvatarUrl(widget.avatarUrl);
    final initial = widget.firstName.isNotEmpty
        ? widget.firstName[0].toUpperCase()
        : 'U';

    return Scaffold(
      appBar: AppBar(
        title: Text('Ma personnalite'),
        backgroundColor: AppColors.primary,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          children: [
            Center(
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 64,
                    backgroundColor: AppColors.primary.withOpacity(0.15),
                    backgroundImage: avatarUrl != null
                        ? NetworkImage(avatarUrl)
                        : null,
                    child: avatarUrl == null
                        ? Text(
                            initial,
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          )
                        : null,
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: InkWell(
                      onTap: _openEditor,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.primary.withOpacity(0.4),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.12),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.edit,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 12),
            Text(
              name,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
                border: Border.all(color: AppColors.primary.withOpacity(0.12)),
              ),
              child: Text(
                _summary,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: Colors.black87,
                  height: 1.35,
                ),
              ),
            ),
            if (_answers.isEmpty)
              Padding(
                padding: EdgeInsets.only(top: 12),
                child: ElevatedButton.icon(
                  onPressed: _openEditor,
                  icon: Icon(Icons.assignment),
                  label: Text('Remplir le questionnaire'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
