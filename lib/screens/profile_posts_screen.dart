import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import 'package:image_picker/image_picker.dart';

import 'package:video_player/video_player.dart';

import '../services/user_service.dart' hide debugPrint;

import '../services/auth_service.dart';

import '../models/social.dart';

import '../config/endpoints.dart';

class ProfilePostsScreen extends StatefulWidget {
  final bool openCreate;

  ProfilePostsScreen({super.key, this.openCreate = false});

  @override
  State<ProfilePostsScreen> createState() => _ProfilePostsScreenState();
}

class _ProfilePostsScreenState extends State<ProfilePostsScreen> {
  bool _loading = true;
  bool _deleting = false;

  List<PostItem> _posts = [];
  final Set<int> _selectedPostIds = <int>{};

  final ImagePicker _imagePicker = ImagePicker();

  int? _userId;

  @override
  void initState() {
    super.initState();

    _load();

    if (widget.openCreate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openCreatePost();
        }
      });
    }
  }

  Future<void> _load() async {
    _userId = await ApiService.getUserId();

    if (_userId == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    setState(() => _loading = true);

    try {
      final posts = await UserService.getPosts(userId: _userId);

      if (!mounted) return;

      setState(() {
        _posts = posts;
        _selectedPostIds.removeWhere((id) => !posts.any((p) => p.id == id));

        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openCreatePost() async {
    final choice = await showModalBottomSheet<String>(
      context: context,

      backgroundColor: Colors.white,

      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),

      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: [
              ListTile(
                leading: Icon(Icons.photo_library),

                title: Text('Photo depuis la galerie'),

                onTap: () => Navigator.pop(context, 'image_gallery'),
              ),

              ListTile(
                leading: Icon(Icons.photo_camera),

                title: Text('Prendre une photo'),

                onTap: () => Navigator.pop(context, 'image_camera'),
              ),

              ListTile(
                leading: Icon(Icons.video_library),

                title: Text('Video depuis la galerie'),

                onTap: () => Navigator.pop(context, 'video_gallery'),
              ),

              ListTile(
                leading: Icon(Icons.videocam),

                title: Text('Enregistrer une video'),

                onTap: () => Navigator.pop(context, 'video_camera'),
              ),

              SizedBox(height: 8),
            ],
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
    } else if (choice == 'video_camera') {
      mediaType = 'video';

      file = await _imagePicker.pickVideo(source: ImageSource.camera);
    }

    if (file == null) return;

    final captionController = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,

      builder: (_) => AlertDialog(
        title: Text('Ajouter une legende'),

        content: TextField(
          controller: captionController,

          decoration: InputDecoration(hintText: 'Dites quelque chose...'),

          maxLines: 3,
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler'),
          ),

          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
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

      await _load();

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Publication ajoutee')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    }
  }

  bool get _selectionMode => _selectedPostIds.isNotEmpty;

  void _toggleSelection(PostItem post) {
    setState(() {
      if (_selectedPostIds.contains(post.id)) {
        _selectedPostIds.remove(post.id);
      } else {
        _selectedPostIds.add(post.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedPostIds.isEmpty) return;
    setState(() => _selectedPostIds.clear());
  }

  Future<void> _deleteSelectedPosts() async {
    if (_selectedPostIds.isEmpty || _deleting) return;
    final count = _selectedPostIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Supprimer les photos'),
        content: Text('Supprimer les $count photo(s) selectionnee(s) ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _deleting = true);
    try {
      final ids = _selectedPostIds.toList();
      for (final id in ids) {
        await UserService.deletePost(id);
      }
      if (!mounted) return;
      setState(() {
        _posts.removeWhere((p) => _selectedPostIds.contains(p.id));
        _selectedPostIds.clear();
        _deleting = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$count photo(s) supprimee(s).')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur de suppression: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildLikesBadge(int likesCount) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite, size: 12, color: Colors.white),
          SizedBox(width: 4),
          Text(
            '$likesCount',
            style: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  void _openMediaPreview(PostItem post) {
    final mediaUrl = post.mediaUrl.isEmpty ? '' : _resolveUrl(post.mediaUrl);
    if (mediaUrl.isEmpty) return;
    final isVideo = post.mediaType == 'video';
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(12),
        child: Stack(
          children: [
            Positioned.fill(
              child: Hero(
                tag: 'profile-post-${post.id}',
                child: isVideo
                    ? _VideoPlayerTile(url: mediaUrl)
                    : InteractiveViewer(
                        minScale: 1,
                        maxScale: 4,
                        child: Image.network(mediaUrl, fit: BoxFit.contain),
                      ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostTile(PostItem post) {
    final mediaUrl = post.mediaUrl.isEmpty ? '' : _resolveUrl(post.mediaUrl);
    final isVideo = post.mediaType == 'video';
    final selected = _selectedPostIds.contains(post.id);
    
    // Générer une URL de vignette pour les vidéos (si disponible)
    String? thumbnailUrl;
    if (isVideo && mediaUrl.isNotEmpty) {
      // Essayer d'utiliser le même URL pour la vignette
      thumbnailUrl = mediaUrl;
    }
    
    return GestureDetector(
      onLongPress: () => _toggleSelection(post),
      onTap: _selectionMode
          ? () => _toggleSelection(post)
          : () => _openMediaPreview(post),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Hero(
              tag: 'profile-post-${post.id}',
              child: mediaUrl.isEmpty
                  ? Container(color: Colors.black12)
                  : isVideo
                      ? _VideoThumbnail(url: thumbnailUrl ?? mediaUrl)
                      : Image.network(
                          mediaUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 300,
                          cacheHeight: 300,
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return Container(
                              color: Colors.black12,
                              child: Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    value: loadingProgress.expectedTotalBytes != null
                                        ? loadingProgress.cumulativeBytesLoaded /
                                            loadingProgress.expectedTotalBytes!
                                        : null,
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              color: Colors.black12,
                              child: Icon(Icons.broken_image, color: Colors.grey),
                            );
                          },
                        ),
            ),
            if (isVideo)
              Container(
                color: Colors.black.withOpacity(0.2),
                alignment: Alignment.center,
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            if (selected)
              Container(
                color: AppColors.primary.withOpacity(0.35),
                alignment: Alignment.center,
                child: Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: _buildLikesBadge(post.likesCount),
            ),
          ],
        ),
      ),
    );
  }

  String _resolveUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    final rel = url.startsWith('/') ? url.substring(1) : url;

    return Endpoints.mediaProxy(rel);
  }

  @override
  Widget build(BuildContext context) {
    // Afficher toutes les publications (images et vidéos)
    final photoPosts = _posts;
    final width = MediaQuery.of(context).size.width;
    final crossAxisCount = width >= 1200
        ? 6
        : width >= 900
        ? 5
        : width >= 600
        ? 4
        : 4;

    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(onPressed: _clearSelection, icon: Icon(Icons.close))
            : null,
        title: Text(
          _selectionMode
              ? '${_selectedPostIds.length} selectionnee(s)'
              : 'Mes photos',
        ),

        backgroundColor: AppColors.primary,
        actions: _selectionMode
            ? [
                IconButton(
                  onPressed: _deleting ? null : _deleteSelectedPosts,
                  icon: _deleting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : Icon(Icons.delete_outline_rounded),
                ),
              ]
            : null,
      ),

      body: _loading
          ? Center(child: CircularProgressIndicator())
          : photoPosts.isEmpty
          ? Center(child: Text('Aucune publication pour le moment.'))
          : NotificationListener<ScrollNotification>(
              onNotification: (scrollInfo) => false,
              child: GridView.builder(
                cacheExtent: 500,
                padding: EdgeInsets.all(8),
                itemCount: photoPosts.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                  childAspectRatio: 1,
                ),
                itemBuilder: (context, index) =>
                    _buildPostTile(photoPosts[index]),
              ),
            ),

      floatingActionButton: FloatingActionButton(
        onPressed: _selectionMode ? null : _openCreatePost,

        backgroundColor: AppColors.primary,

        child: Icon(Icons.add, color: Colors.white),
      ),
    );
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
  bool _isInitializing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeController();
  }

  Future<void> _initializeController() async {
    try {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..setLooping(true);
      await _controller.initialize();
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    } catch (e) {
      debugPrint('Erreur initialization vidéo: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    try {
      if (_controller.value.isInitialized) {
        _controller.dispose();
      }
    } catch (e) {
      debugPrint('Erreur dispose vidéo: $e');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isInitializing) {
      return Container(
        height: 200,
        color: Colors.black12,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Chargement de la vidéo...',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
    }

    if (_error != null || !_controller.value.isInitialized) {
      return Container(
        height: 200,
        color: Colors.black12,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: Colors.white, size: 48),
              SizedBox(height: 8),
              Text(
                'Impossible de lire la vidéo',
                style: TextStyle(color: Colors.white),
              ),
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    _error!.length > 50 
                        ? '${_error!.substring(0, 50)}...'
                        : _error!,
                    style: TextStyle(color: Colors.white54, fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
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
          // Bouton play/pause visible
          IconButton(
            icon: Icon(
              _controller.value.isPlaying
                  ? Icons.pause_circle
                  : Icons.play_circle,
              color: Colors.white,
              size: 64,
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

// Widget pour afficher une vignette de vidéo dans la grille
class _VideoThumbnail extends StatefulWidget {
  final String url;

  const _VideoThumbnail({required this.url});

  @override
  State<_VideoThumbnail> createState() => _VideoThumbnailState();
}

class _VideoThumbnailState extends State<_VideoThumbnail> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    // Utiliser un délai pour éviter de bloquer le scrolling
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initializeController();
      }
    });
  }

  Future<void> _initializeController() async {
    if (_controller != null) return;
    
    try {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..setVolume(0);
      await _controller!.initialize();
      await _controller!.seekTo(Duration.zero);
      if (mounted && _controller!.value.isInitialized) {
        setState(() {
          _isInitialized = true;
        });
        // Arrêter la vidéo après l'initialisation pour ne pas utiliser de ressources
        _controller!.pause();
      }
    } catch (e) {
      debugPrint('Erreur vignette vidéo: $e');
      if (mounted) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError || !_isInitialized || _controller == null || !_controller!.value.isInitialized) {
      // En cas d'erreur ou en cours de chargement, afficher une icône
      return Container(
        color: Colors.black,
        child: Center(
          child: Icon(
            Icons.videocam,
            color: Colors.white54,
            size: 32,
          ),
        ),
      );
    }
    
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: _controller!.value.size.width,
        height: _controller!.value.size.height,
        child: VideoPlayer(_controller!),
      ),
    );
  }
}
