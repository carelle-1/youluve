class MediaStorageConfig {
  // Cloudinary config. You can still override via --dart-define.
  // The defaults below allow uploads to work in release even when
  // --dart-define values are not passed.
  static const String cloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: 'demjpkcfj',
  );
  static const String cloudinaryUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
    defaultValue: 'youluve_upload',
  );

  // If true, tries Cloudinary first and avoids Firebase billing dependency.
  // Override with --dart-define=PREFER_CLOUDINARY=false if needed.
  static const bool preferCloudinary = bool.fromEnvironment(
    'PREFER_CLOUDINARY',
    defaultValue: true,
  );

  // Optional explicit Firebase Storage bucket override.
  // Example:
  // flutter run --dart-define=FIREBASE_STORAGE_BUCKET=proyouluve.appspot.com
  static const String firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
    defaultValue: '',
  );

  static bool get isCloudinaryEnabled =>
      cloudinaryCloudName.trim().isNotEmpty &&
      cloudinaryUploadPreset.trim().isNotEmpty;
}
