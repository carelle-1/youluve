import '../theme/app_colors.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/auth_service.dart';

class LoginScreen extends StatefulWidget {
  LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final _usernameController = TextEditingController();

  final _passwordController = TextEditingController();

  bool _isLoading = false;

  bool _obscurePassword = true;

  @override
  void dispose() {
    _usernameController.dispose();

    _passwordController.dispose();

    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final username = _usernameController.text.trim();

      final password = _passwordController.text;

      final result = await AuthService.loginWithUsername(
        username: username,
        password: password,
      );

      if (result['success'] == true) {
        final user = result['data']['user'] as Map<String, dynamic>;
        final role = (user['role'] ?? '').toString().trim().toLowerCase();

        if (role == 'admin' || role == 'super_admin') {
          Navigator.pushReplacementNamed(
            context,
            kIsWeb ? '/admin' : '/admin-mobile',
          );
        } else if (role == 'encadreur') {
          Navigator.pushReplacementNamed(context, '/encadreur');
        } else {
          Navigator.pushReplacementNamed(context, '/home');
        }
      } else {
        _showErrorSnackbar(result['error'].toString());
      }
    } catch (e) {
      _showErrorSnackbar('Erreur de connexion: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showErrorSnackbar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardVisible = MediaQuery.of(context).viewInsets.bottom > 0;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,

            end: Alignment.bottomCenter,

            colors: [
              // AppColors.bg,

              // AppColors.bgLight,

              // AppColors.bgAlt,
              Color.fromARGB(255, 248, 183, 234),

              Color.fromARGB(255, 247, 135, 204),

              Color.fromARGB(255, 231, 71, 151),
            ],
          ),
        ),

        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  physics: BouncingScrollPhysics(),

                  child: Padding(
                    padding: EdgeInsets.all(24.0),

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [
                        // Bouton retour
                        IconButton(
                          onPressed: () => Navigator.pop(context),

                          icon: Icon(
                            Icons.arrow_back,
                            color: AppColors.primaryDark,
                          ),
                        ),

                        SizedBox(height: 20),

                        // Logo au-dessus du card
                        Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),

                            child: SizedBox(
                              width: 120,

                              height: 120,

                              child: Image.asset(
                                'assets/icon/LoVe.png',

                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),

                        SizedBox(height: 16),

                        // Card principale (Connexion -> Pas encore de compte)
                        Card(
                          color: Colors.white,

                          elevation: 6,

                          shadowColor: Colors.black12,

                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),

                          child: Padding(
                            padding: EdgeInsets.all(20),

                            child: Form(
                              key: _formKey,

                              child: Column(
                                children: [
                                  // Titre
                                  Center(
                                    child: Text(
                                      'Connexion',

                                      style: TextStyle(
                                        fontSize: 32,

                                        fontWeight: FontWeight.bold,

                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                  ),

                                  SizedBox(height: 30),

                                  // Pseudo
                                  TextFormField(
                                    controller: _usernameController,

                                    decoration: InputDecoration(
                                      labelText: 'Pseudo',

                                      prefixIcon: Icon(
                                        Icons.person,
                                        color: AppColors.primary,
                                      ),

                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),

                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),

                                        borderSide: BorderSide(
                                          color: AppColors.primary,
                                          width: 2,
                                        ),
                                      ),
                                    ),

                                    keyboardType: TextInputType.name,

                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Veuillez entrer votre pseudo';
                                      }

                                      return null;
                                    },
                                  ),

                                  SizedBox(height: 20),

                                  // Mot de passe
                                  TextFormField(
                                    controller: _passwordController,
                                    keyboardType: TextInputType.visiblePassword,
                                    textInputAction: TextInputAction.done,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    onFieldSubmitted: (_) {
                                      if (!_isLoading) _login();
                                    },

                                    decoration: InputDecoration(
                                      labelText: 'Mot de passe',

                                      prefixIcon: Icon(
                                        Icons.lock,
                                        color: AppColors.primary,
                                      ),

                                      suffixIcon: IconButton(
                                        onPressed: () {
                                          setState(() {
                                            _obscurePassword =
                                                !_obscurePassword;
                                          });
                                        },
                                        tooltip: _obscurePassword
                                            ? 'Afficher le mot de passe'
                                            : 'Masquer le mot de passe',
                                        icon: Icon(
                                          _obscurePassword
                                              ? Icons.visibility
                                              : Icons.visibility_off,
                                          color: AppColors.primary,
                                          size: 22,
                                        ),
                                      ),

                                      contentPadding: EdgeInsets.symmetric(
                                        vertical: 16,
                                        horizontal: 12,
                                      ),

                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),

                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),

                                        borderSide: BorderSide(
                                          color: AppColors.primary,
                                          width: 2,
                                        ),
                                      ),
                                    ),

                                    obscureText: _obscurePassword,

                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Veuillez entrer votre mot de passe';
                                      }

                                      if (value.length < 6) {
                                        return 'Le mot de passe doit contenir au moins 6 caract?res';
                                      }

                                      return null;
                                    },
                                  ),

                                  SizedBox(height: 30),

                                  // Bouton de connexion
                                  Container(
                                    width: double.infinity,

                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),

                                      gradient: LinearGradient(
                                        colors: [
                                          Color(0xFFFF7FB8),

                                          AppColors.primary,

                                          AppColors.primaryDark,
                                        ],

                                        begin: Alignment.centerLeft,

                                        end: Alignment.centerRight,
                                      ),

                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.primary.withOpacity(
                                            0.3,
                                          ),

                                          blurRadius: 10,

                                          offset: Offset(0, 4),
                                        ),
                                      ],
                                    ),

                                    child: ElevatedButton(
                                      onPressed: _isLoading ? null : _login,

                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.transparent,

                                        foregroundColor: Colors.white,

                                        padding: EdgeInsets.symmetric(
                                          vertical: 16,
                                        ),

                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),

                                        elevation: 0,

                                        shadowColor: Colors.transparent,
                                      ),

                                      child: _isLoading
                                          ? SizedBox(
                                              height: 24,

                                              width: 24,

                                              child: CircularProgressIndicator(
                                                color: Colors.white,

                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Text(
                                              'Se connecter',

                                              style: TextStyle(
                                                fontSize: 18,

                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                    ),
                                  ),

                                  SizedBox(height: 20),

                                  // Lien d'inscription
                                  Center(
                                    child: TextButton(
                                      onPressed: () {
                                        Navigator.pushNamed(
                                          context,
                                          '/register',
                                        );
                                      },

                                      child: Text(
                                        'Pas encore de compte ? S\'inscrire',

                                        style: TextStyle(
                                          color: AppColors.primaryDark,

                                          fontSize: 16,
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
                  ),
                ),
              ),

              SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
