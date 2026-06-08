import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_colors.dart';
import '../services/user_service.dart';
import '../services/auth_service.dart';
import '../config/endpoints.dart';

enum VerificationStep {
  idCard, // Étape 1: Pièce d'identité
  selfie, // Étape 2: Selfie
  liveness, // Étape 3: Vérification vidéo (liveness)
  complete, // Terminé
}

enum LivenessAction { blink, smile, mouthOpen, turnLeft, turnRight }

// Thème vérification (dominante rose et blanc)
const Color binanceYellow = Color(0xFFE91E63);
const Color binanceBlack = Color(0xFF880E4F);
const Color binanceDark = Color(0xFFAD1457);

class BinanceVerificationScreen extends StatefulWidget {
  const BinanceVerificationScreen({super.key});

  @override
  State<BinanceVerificationScreen> createState() =>
      _BinanceVerificationScreenState();
}

class _BinanceVerificationScreenState extends State<BinanceVerificationScreen> {
  VerificationStep _currentStep = VerificationStep.idCard;

  // Pour pièce d'identité
  final ImagePicker _imagePicker = ImagePicker();
  String? _idCardFrontPath;
  String? _idCardBackPath;
  bool _uploadingIdCard = false;
  final TextEditingController _fullNameController = TextEditingController();

  // Pour selfie
  String? _selfiePath;
  bool _uploadingSelfie = false;

  // Pour liveness
  CameraController? _cameraController;
  FaceDetector? _faceDetector;
  bool _initializing = true;
  bool _processing = false;
  bool _streaming = false;
  bool _uploading = false;
  DateTime? _lastAnalysisAt;
  Size? _lastImageSize;
  String _status = 'Préparez-vous pour la vérification vidéo...';
  List<LivenessAction> _actions = [];
  int _actionIndex = 0;
  int _actionStreak = 0;
  bool _singleFace = true;
  bool _verified = false;
  String? _livenessPath;

  // Instructions pour liveness
  final List<String> _livenessInstructions = [
    'Clignez des yeux',
    'Souriez',
    'Ouvrez la bouche',
    'Tournez la tête à gauche',
    'Tournez la tête à droite',
  ];

  // Thème vérification (dominante rose et blanc)
  static const Color binanceYellow = Color(0xFFE91E63);
  static const Color binanceBlack = Color(0xFF880E4F);
  static const Color binanceDark = Color(0xFFAD1457);

  @override
  void initState() {
    super.initState();
    _prefillFullName();
    _initCamera();
  }

  @override
  void dispose() {
    _stopStream();
    _fullNameController.dispose();
    _cameraController?.dispose();
    _faceDetector?.close();
    super.dispose();
  }

  Future<void> _prefillFullName() async {
    try {
      final profile = await AuthService.getProfile();
      if (!mounted) return;
      if (profile['success'] == true &&
          profile['data'] is Map<String, dynamic>) {
        final data = profile['data'] as Map<String, dynamic>;
        final first = (data['first_name'] ?? '').toString().trim();
        final last = (data['last_name'] ?? '').toString().trim();
        final full = '$first $last'.trim();
        if (full.isNotEmpty && _fullNameController.text.trim().isEmpty) {
          _fullNameController.text = full;
        }
      }
    } catch (_) {}
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _cameraController = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await _cameraController!.initialize();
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
      _status = 'Impossible d\'ouvrir la caméra: $e';
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  List<LivenessAction> _buildActions() {
    final base = [
      LivenessAction.blink,
      LivenessAction.smile,
      LivenessAction.mouthOpen,
      LivenessAction.turnLeft,
      LivenessAction.turnRight,
    ];
    base.shuffle(Random());
    return base.take(3).toList();
  }

  String _getActionLabel(LivenessAction action) {
    switch (action) {
      case LivenessAction.blink:
        return 'Clignez des yeux';
      case LivenessAction.smile:
        return 'Souriez largement';
      case LivenessAction.mouthOpen:
        return 'Ouvrez la bouche grand';
      case LivenessAction.turnLeft:
        return 'Tournez la tête à gauche';
      case LivenessAction.turnRight:
        return 'Tournez la tête à droite';
    }
  }

  String _getActionIcon(LivenessAction action) {
    switch (action) {
      case LivenessAction.blink:
        return 'Blink';
      case LivenessAction.smile:
        return 'Smile';
      case LivenessAction.mouthOpen:
        return 'Mouth';
      case LivenessAction.turnLeft:
        return 'Left';
      case LivenessAction.turnRight:
        return 'Right';
    }
  }

  // ========== ÉTAPE 1: PIÈCE D'IDENTITÉ ==========

  Future<void> _pickIdCardFront() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildImageSourceSheet(),
    );
    if (source == null) return;

    final file = await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1200,
    );
    if (file != null && mounted) {
      setState(() => _idCardFrontPath = file.path);
    }
  }

  Future<void> _pickIdCardBack() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildImageSourceSheet(),
    );
    if (source == null) return;

    final file = await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1200,
    );
    if (file != null && mounted) {
      setState(() => _idCardBackPath = file.path);
    }
  }

  Widget _buildImageSourceSheet() {
    return Container(
      decoration: BoxDecoration(
        color: Color(0xFFAD1457),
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
                child: Icon(Icons.photo_library, color: Colors.white),
              ),
              title: Text(
                'Choisir depuis la galerie',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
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
                child: Icon(Icons.photo_camera, color: Colors.white),
              ),
              title: Text(
                'Prendre une photo',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _submitIdCard() async {
    final fullName = _fullNameController.text.trim();
    if (fullName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Veuillez entrer votre nom complet'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    if (_idCardFrontPath == null || _idCardBackPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Veuillez sélectionner les deux côtés de votre pièce d\'identité',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _uploadingIdCard = true);

    try {
      await UserService.uploadIdCard(
        frontPath: _idCardFrontPath!,
        backPath: _idCardBackPath!,
        fullName: fullName,
      );

      if (mounted) {
        setState(() {
          _currentStep = VerificationStep.selfie;
          _uploadingIdCard = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingIdCard = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildIdCardStep() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Titre
          Center(
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: binanceYellow.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.badge, color: Colors.white, size: 40),
                ),
                SizedBox(height: 16),
                Text(
                  'Vérification d\'identité',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Veuillez fournir votre pièce d\'identité',
                  style: TextStyle(fontSize: 14, color: Colors.white70),
                ),
              ],
            ),
          ),
          SizedBox(height: 32),

          // Instructions
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: binanceYellow.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: binanceYellow.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: Colors.white),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Assurez-vous que la photo est nette et que toutes les informations sont lisibles.',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 24),

          Text(
            'Nom complet (comme sur la carte)',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 8),
          TextField(
            controller: _fullNameController,
            textCapitalization: TextCapitalization.words,
            style: TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Ex: Marie Claire Dupont',
              hintStyle: TextStyle(color: Colors.white60),
              filled: true,
              fillColor: Colors.white.withOpacity(0.10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.white24),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.white24),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: binanceYellow),
              ),
            ),
          ),
          SizedBox(height: 20),

          // Carte recto
          Text(
            'Face avant de la pièce d\'identité',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 8),
          GestureDetector(
            onTap: _pickIdCardFront,
            child: Container(
              height: 180,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _idCardFrontPath != null
                      ? binanceYellow
                      : Color(0xFFF8BBD0),
                  width: 2,
                ),
              ),
              child: _idCardFrontPath != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_idCardFrontPath!),
                        fit: BoxFit.cover,
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate,
                          size: 48,
                          color: Colors.grey[500],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Cliquez pour ajouter',
                          style: TextStyle(color: Colors.grey[500]),
                        ),
                      ],
                    ),
            ),
          ),
          SizedBox(height: 20),

          // Carte verso
          Text(
            'Face arrière de la pièce d\'identité',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 8),
          GestureDetector(
            onTap: _pickIdCardBack,
            child: Container(
              height: 180,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _idCardBackPath != null
                      ? binanceYellow
                      : Color(0xFFF8BBD0),
                  width: 2,
                ),
              ),
              child: _idCardBackPath != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_idCardBackPath!),
                        fit: BoxFit.cover,
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate,
                          size: 48,
                          color: Colors.grey[500],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Cliquez pour ajouter',
                          style: TextStyle(color: Colors.grey[500]),
                        ),
                      ],
                    ),
            ),
          ),
          SizedBox(height: 32),

          // Bouton valider
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _uploadingIdCard ? null : _submitIdCard,
              style: ElevatedButton.styleFrom(
                backgroundColor: binanceYellow,
                foregroundColor: binanceBlack,
                padding: EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _uploadingIdCard
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(binanceBlack),
                      ),
                    )
                  : Text(
                      'Continuer',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ========== ÉTAPE 2: SELFIE ==========

  Future<void> _takeSelfie() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildImageSourceSheet(),
    );
    if (source == null) return;

    final file = await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 800,
    );
    if (file != null && mounted) {
      setState(() => _selfiePath = file.path);
    }
  }

  Future<void> _submitSelfie() async {
    if (_selfiePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Veuillez prendre un selfie'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _uploadingSelfie = true);

    try {
      await UserService.uploadSelfieVerification(selfiePath: _selfiePath!);

      if (mounted) {
        setState(() {
          _currentStep = VerificationStep.liveness;
          _uploadingSelfie = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingSelfie = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildSelfieStep() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Titre
          Center(
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: binanceYellow.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.face, color: Colors.white, size: 40),
                ),
                SizedBox(height: 16),
                Text(
                  'Prise de selfie',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Prenez un selfie pour vérification',
                  style: TextStyle(fontSize: 14, color: Colors.white70),
                ),
              ],
            ),
          ),
          SizedBox(height: 32),

          // Instructions
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.green.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.green.withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.white),
                    SizedBox(width: 8),
                    Text(
                      'Conseils pour un bon selfie:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.green[300],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  '• Regardez directement la caméra',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
                Text(
                  '• Assurez un bon éclairage',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
                Text(
                  '• Votre visage doit être visible entièrement',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
                Text(
                  '• Retirez vos lunettes de soleil',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
          SizedBox(height: 24),

          // Zone selfie
          Center(
            child: GestureDetector(
              onTap: _takeSelfie,
              child: Container(
                width: 250,
                height: 320,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _selfiePath != null
                        ? binanceYellow
                        : Color(0xFFF8BBD0),
                    width: 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: binanceYellow.withOpacity(0.2),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: _selfiePath != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(17),
                        child: Image.file(
                          File(_selfiePath!),
                          fit: BoxFit.cover,
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: binanceYellow.withOpacity(0.1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.camera_alt,
                              size: 50,
                              color: binanceYellow,
                            ),
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Cliquez pour prendre\nun selfie',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          SizedBox(height: 32),

          // Bouton valider
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _uploadingSelfie ? null : _submitSelfie,
              style: ElevatedButton.styleFrom(
                backgroundColor: binanceYellow,
                foregroundColor: binanceBlack,
                padding: EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _uploadingSelfie
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(binanceBlack),
                      ),
                    )
                  : Text(
                      'Continuer',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ========== ÉTAPE 3: LIVENESS (VÉRIFICATION VIDÉO) ==========

  Future<void> _startLiveness() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized)
      return;

    _actions = _buildActions();
    _actionIndex = 0;
    _actionStreak = 0;
    _status = _getActionLabel(_actions[_actionIndex]);
    setState(() {});
    await _startStream();
  }

  Future<void> _startStream() async {
    if (_cameraController == null || _streaming) return;
    _streaming = true;
    await _cameraController!.startImageStream(_processCameraImage);
  }

  Future<void> _stopStream() async {
    if (_cameraController == null || !_streaming) return;
    await _cameraController!.stopImageStream();
    _streaming = false;
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_processing || _faceDetector == null || _verified) return;
    _processing = true;

    try {
      final now = DateTime.now();
      if (_lastAnalysisAt != null &&
          now.difference(_lastAnalysisAt!) <
              const Duration(milliseconds: 200)) {
        return;
      }
      _lastAnalysisAt = now;
      _lastImageSize = Size(image.width.toDouble(), image.height.toDouble());

      final input = _inputImageFromCameraImage(image, _cameraController!);
      final faces = await _faceDetector!.processImage(input);

      if (faces.isEmpty) {
        _actionStreak = 0;
        if (mounted && !_status.startsWith('Aucun')) {
          setState(() {
            _status = 'Aucun visage détecté. Approchez-vous de la caméra.';
          });
        }
        return;
      }

      if (faces.length != 1) {
        _singleFace = false;
        _actionStreak = 0;
        if (mounted) {
          setState(() {
            _status = 'Un seul visage doit être visible.';
          });
        }
        return;
      }

      _singleFace = true;
      if (mounted && _status.startsWith('Un seul')) {
        setState(() {
          _status = _getActionLabel(_actions[_actionIndex]);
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
                _status = _getActionLabel(_actions[_actionIndex]);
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
      // Ignorer les erreurs de frame
    } finally {
      _processing = false;
    }
  }

  bool _checkAction(Face face, LivenessAction action) {
    switch (action) {
      case LivenessAction.blink:
        final leftEye = face.leftEyeOpenProbability ?? 1.0;
        final rightEye = face.rightEyeOpenProbability ?? 1.0;
        return leftEye < 0.25 && rightEye < 0.25;

      case LivenessAction.smile:
        final smile = face.smilingProbability ?? 0.0;
        return smile > 0.65;

      case LivenessAction.mouthOpen:
        // Amélioration: utiliser un seuil beaucoup plus sensible
        // et plusieurs méthodes de détection
        final faceHeight = face.boundingBox.height;

        // Méthode 1: Contours des lèvres (le plus fiable)
        final upperContour = face.contours[FaceContourType.upperLipBottom];
        final lowerContour = face.contours[FaceContourType.lowerLipTop];

        if (upperContour != null &&
            lowerContour != null &&
            upperContour.points.isNotEmpty &&
            lowerContour.points.isNotEmpty) {
          final upperY =
              upperContour.points.map((p) => p.y).reduce((a, b) => a + b) /
              upperContour.points.length;
          final lowerY =
              lowerContour.points.map((p) => p.y).reduce((a, b) => a + b) /
              lowerContour.points.length;
          final gap = (lowerY - upperY).abs();

          // Seuil réduit à 4% de la hauteur du visage (très sensible)
          if (gap > (faceHeight * 0.04)) {
            return true;
          }
        }

        // Méthode 2: Autres contours des lèvres
        final topLip = face.contours[FaceContourType.upperLipTop];
        final bottomLip = face.contours[FaceContourType.lowerLipBottom];

        if (topLip != null &&
            bottomLip != null &&
            topLip.points.isNotEmpty &&
            bottomLip.points.isNotEmpty) {
          final topY =
              topLip.points.map((p) => p.y).reduce((a, b) => a + b) /
              topLip.points.length;
          final bottomY =
              bottomLip.points.map((p) => p.y).reduce((a, b) => a + b) /
              bottomLip.points.length;
          final gap = (bottomY - topY).abs();

          // Seuil réduit à 5%
          if (gap > (faceHeight * 0.05)) {
            return true;
          }
        }

        // Méthode 3: Détection par la hauteur de la bouche par rapport au visage
        // Utiliser tous les points de contour disponibles
        final allMouthPoints = <Point>[];
        for (final contourType in [
          FaceContourType.upperLipBottom,
          FaceContourType.lowerLipTop,
          FaceContourType.upperLipTop,
          FaceContourType.lowerLipBottom,
        ]) {
          final contour = face.contours[contourType];
          if (contour != null && contour.points.isNotEmpty) {
            allMouthPoints.addAll(contour.points);
          }
        }

        if (allMouthPoints.length >= 4) {
          final minY = allMouthPoints
              .map((p) => p.y)
              .reduce((a, b) => a < b ? a : b);
          final maxY = allMouthPoints
              .map((p) => p.y)
              .reduce((a, b) => a > b ? a : b);
          final mouthHeight = maxY - minY;

          // La hauteur de la bouche doit être au moins 3% de la hauteur du visage
          if (mouthHeight > (faceHeight * 0.03)) {
            return true;
          }
        }

        return false;

      case LivenessAction.turnLeft:
        final yaw = _normalizedYaw(face);
        return yaw < -10;

      case LivenessAction.turnRight:
        final yaw = _normalizedYaw(face);
        return yaw > 10;
    }
  }

  double _normalizedYaw(Face face) {
    double yaw = (face.headEulerAngleY ?? 0).toDouble();
    if (yaw.abs() < 0.001) {
      final inferred = _inferYawFromBox(face);
      if (inferred != null) yaw = inferred;
    }
    if (_cameraController?.description.lensDirection ==
        CameraLensDirection.front) {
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

  Future<void> _captureLivenessAndUpload() async {
    if (_cameraController == null) return;

    try {
      setState(() => _uploading = true);
      final file = await _cameraController!.takePicture();
      _livenessPath = file.path;

      final actionLabels = _actions.map(_getActionLabel).toList();

      await UserService.verifyProfile(
        selfiePath: _selfiePath!,
        livenessPath: _livenessPath!,
        actions: actionLabels,
      );

      if (mounted) {
        setState(() {
          _verified = true;
          _status =
              'Demande envoyee. Verification en attente de validation admin.';
          _uploading = false;
          _currentStep = VerificationStep.complete;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'Erreur: $e';
          _uploading = false;
        });
      }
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

  Widget _buildLivenessStep() {
    if (_initializing) {
      return Center(child: CircularProgressIndicator());
    }

    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return Center(child: Text(_status));
    }

    return Stack(
      children: [
        // Caméra
        Positioned.fill(child: CameraPreview(_cameraController!)),

        // Overlay avec guide de visage
        Positioned.fill(
          child: CustomPaint(
            painter: _FaceOverlayPainter(
              isActionSuccess: _actionStreak > 0,
              actionComplete: _actionIndex,
              totalActions: _actions.length,
            ),
          ),
        ),

        // Status en haut
        Positioned(
          left: 0,
          right: 0,
          top: 40,
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: 16),
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: binanceBlack.withOpacity(0.8),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Text(
                  _status,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_actions.isNotEmpty && _actionIndex < _actions.length) ...[
                  SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_actions.length, (index) {
                      return Container(
                        margin: EdgeInsets.symmetric(horizontal: 4),
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: index < _actionIndex
                              ? binanceYellow
                              : index == _actionIndex
                              ? binanceYellow.withOpacity(0.5)
                              : Colors.grey[700],
                        ),
                        child: Center(
                          child: index < _actionIndex
                              ? Icon(Icons.check, size: 14, color: binanceBlack)
                              : Text(
                                  '${index + 1}',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      );
                    }),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Indicateur d'action en cours
        if (!_verified && !_uploading && _streaming)
          Positioned(
            left: 0,
            right: 0,
            bottom: 120,
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                decoration: BoxDecoration(
                  color: _actionStreak > 0 ? binanceYellow : binanceBlack,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: binanceYellow, width: 2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _getActionIcon(
                        _actions.isNotEmpty
                            ? _actions[_actionIndex]
                            : LivenessAction.smile,
                      ),
                      style: TextStyle(fontSize: 24),
                    ),
                    SizedBox(width: 8),
                    Text(
                      _getActionLabel(
                        _actions.isNotEmpty
                            ? _actions[_actionIndex]
                            : LivenessAction.smile,
                      ),
                      style: TextStyle(
                        color: _actionStreak > 0 ? binanceBlack : Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_actionStreak > 0) ...[
                      SizedBox(width: 8),
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(binanceBlack),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

        // Bouton démarrer
        if (!_streaming && !_verified && !_uploading)
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Center(
              child: ElevatedButton.icon(
                onPressed: _startLiveness,
                icon: Icon(Icons.play_arrow),
                label: Text('Commencer la vérification'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: binanceYellow,
                  foregroundColor: binanceBlack,
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
              ),
            ),
          ),

        // Chargement
        if (_uploading)
          Positioned.fill(
            child: Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Envoi de la demande...',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCompleteStep() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: binanceYellow.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle, color: Colors.white, size: 80),
            ),
            SizedBox(height: 24),
            Text(
              'Demande recue',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 12),
            Text(
              'Merci. Votre dossier est en cours de controle. Patientez quelques heures avant la decision finale.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.white70),
            ),
            SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: binanceYellow,
                  foregroundColor: binanceBlack,
                  padding: EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'Terminer',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: binanceDark,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.verified_user, color: Colors.white, size: 28),
            SizedBox(width: 8),
            Text(
              'Vérification d\'identité',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        backgroundColor: binanceBlack,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            if (_currentStep == VerificationStep.idCard) {
              Navigator.pop(context);
            } else if (_currentStep == VerificationStep.selfie) {
              setState(() => _currentStep = VerificationStep.idCard);
            } else if (_currentStep == VerificationStep.liveness) {
              setState(() => _currentStep = VerificationStep.selfie);
            }
          },
        ),
      ),
      body: Column(
        children: [
          // Indicateurs d'étapes Binance
          _buildStepIndicator(),
          // Contenu principal
          Expanded(
            child: _currentStep == VerificationStep.idCard
                ? _buildIdCardStep()
                : _currentStep == VerificationStep.selfie
                ? _buildSelfieStep()
                : _currentStep == VerificationStep.liveness
                ? _buildLivenessStep()
                : _buildCompleteStep(),
          ),
        ],
      ),
    );
  }

  // Indicateur d'étapes style Binance
  Widget _buildStepIndicator() {
    return Container(
      color: binanceBlack,
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _buildStepItem(0, 'Identité', Icons.badge),
          _buildStepConnector(0),
          _buildStepItem(1, 'Selfie', Icons.face),
          _buildStepConnector(1),
          _buildStepItem(2, 'Vidéo', Icons.videocam),
        ],
      ),
    );
  }

  Widget _buildStepItem(int index, String label, IconData icon) {
    final isActive = _getStepIndex() >= index;
    final isCurrent = _getStepIndex() == index;

    return Column(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isActive ? binanceYellow : Colors.grey[800],
            shape: BoxShape.circle,
            border: isCurrent
                ? Border.all(color: Colors.white, width: 2)
                : null,
          ),
          child: Icon(
            isActive ? Icons.check : icon,
            color: isActive ? binanceBlack : Colors.grey,
            size: 20,
          ),
        ),
        SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: isActive ? Colors.white : Colors.grey,
            fontSize: 11,
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  Widget _buildStepConnector(int afterIndex) {
    final isActive = _getStepIndex() > afterIndex;
    return Container(
      width: 40,
      height: 2,
      margin: EdgeInsets.only(bottom: 20),
      color: isActive ? binanceYellow : Colors.grey[800],
    );
  }

  int _getStepIndex() {
    switch (_currentStep) {
      case VerificationStep.idCard:
        return 0;
      case VerificationStep.selfie:
        return 1;
      case VerificationStep.liveness:
        return 2;
      case VerificationStep.complete:
        return 3;
    }
  }
}

// Painter pour l'overlay du visage
class _FaceOverlayPainter extends CustomPainter {
  final bool isActionSuccess;
  final int actionComplete;
  final int totalActions;

  _FaceOverlayPainter({
    required this.isActionSuccess,
    required this.actionComplete,
    required this.totalActions,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.35;

    // Couleur Binance
    final binanceYellow = Color(0xFFF0B90B);
    final binanceBlack = Color(0xFF1E1E1E);

    // Dessiner un cercle guide
    final circlePaint = Paint()
      ..color = isActionSuccess ? binanceYellow : Colors.white.withOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    canvas.drawCircle(center, radius, circlePaint);

    // Coins arrondis
    final cornerLength = radius * 0.3;
    final cornerPaint = Paint()
      ..color = isActionSuccess ? binanceYellow : binanceYellow
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    // Dessiner les coins
    // Coin haut gauche
    canvas.drawLine(
      Offset(center.dx - radius, center.dy - radius + cornerLength),
      Offset(center.dx - radius, center.dy - radius),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(center.dx - radius, center.dy - radius),
      Offset(center.dx - radius + cornerLength, center.dy - radius),
      cornerPaint,
    );

    // Coin haut droite
    canvas.drawLine(
      Offset(center.dx + radius - cornerLength, center.dy - radius),
      Offset(center.dx + radius, center.dy - radius),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(center.dx + radius, center.dy - radius),
      Offset(center.dx + radius, center.dy - radius + cornerLength),
      cornerPaint,
    );

    // Coin bas gauche
    canvas.drawLine(
      Offset(center.dx - radius, center.dy + radius - cornerLength),
      Offset(center.dx - radius, center.dy + radius),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(center.dx - radius, center.dy + radius),
      Offset(center.dx - radius + cornerLength, center.dy + radius),
      cornerPaint,
    );

    // Coin bas droite
    canvas.drawLine(
      Offset(center.dx + radius - cornerLength, center.dy + radius),
      Offset(center.dx + radius, center.dy + radius),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(center.dx + radius, center.dy + radius),
      Offset(center.dx + radius, center.dy + radius - cornerLength),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
