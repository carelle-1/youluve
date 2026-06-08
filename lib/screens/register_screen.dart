import 'package:flutter/material.dart';

import '../services/auth_service.dart';

class RegisterScreen extends StatefulWidget {
  RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController = TextEditingController();
  final TextEditingController _dateController = TextEditingController();

  DateTime? _selectedDate;
  String? _selectedGender;
  int _currentStep = 0;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      locale: Locale('fr', 'FR'),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _dateController.text =
            '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
      });
    }
  }

  bool _validateStep0() {
    final email = _emailController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

    if (email.isEmpty || username.isEmpty || password.isEmpty) {
      _showMessage('Veuillez remplir l\'email, le pseudo et le mot de passe.');
      return false;
    }
    if (!emailRegex.hasMatch(email)) {
      _showMessage('Veuillez saisir une adresse email valide.');
      return false;
    }
    if (password.length < 6) {
      _showMessage('Le mot de passe doit contenir au moins 6 caract\u00E8res.');
      return false;
    }
    return true;
  }

  bool _validateStep1() {
    final confirm = _confirmPasswordController.text;
    final password = _passwordController.text;

    if (confirm.isEmpty) {
      _showMessage('Veuillez confirmer le mot de passe.');
      return false;
    }
    if (password != confirm) {
      _showMessage('Les mots de passe ne correspondent pas.');
      return false;
    }
    if (_selectedGender == null) {
      _showMessage('Veuillez s\u00E9lectionner votre sexe.');
      return false;
    }
    if (_selectedDate == null) {
      _showMessage('Veuillez s\u00E9lectionner votre date de naissance.');
      return false;
    }
    return true;
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.orange),
    );
  }

  void _nextStep() {
    if (_currentStep == 0) {
      if (_validateStep0()) {
        setState(() => _currentStep = 1);
      }
    }
  }

  Future<void> _register() async {
    if (!_validateStep0() || !_validateStep1()) return;

    setState(() => _isLoading = true);
    try {
      final result = await AuthService.register(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        username: _usernameController.text.trim(),
        lastName: '-',
        phone: '0000000000',
        birthDate: _selectedDate!,
        gender: _selectedGender!,
      );

      if (!mounted) return;
      if (result['success'] == true) {
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        final error = result['error'];
        final msg = error is Map && error['detail'] != null
            ? error['detail'].toString()
            : error.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    final topHeight = height * 0.52;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            height: topHeight,
            width: double.infinity,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFE0006C),
                  Color(0xFFFF7FB8),
                ],
              ),
              borderRadius: BorderRadius.circular(36),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 16,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/icon/logo_white.png',
                    width: 150,
                    height: 150,
                    fit: BoxFit.contain,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Cr\u00E9ez votre compte',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      color: Colors.white,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: BouncingScrollPhysics(),
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Column(
                  children: [
                    Text(
                      'Bienvenue',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFE0006C),
                      ),
                    ),
                    SizedBox(height: 8),
                    _buildStepIndicator(),
                    SizedBox(height: 16),
                    if (_currentStep == 0) ...[
                      _buildInputField(
                        icon: Icons.email_outlined,
                        hint: 'Email',
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      SizedBox(height: 14),
                      _buildInputField(
                        iconAsset: 'assets/icon/user.png',
                        hint: 'Pseudo',
                        controller: _usernameController,
                        keyboardType: TextInputType.name,
                      ),
                      SizedBox(height: 14),
                      _buildInputField(
                        iconAsset: 'assets/icon/login.png',
                        hint: 'Mot de passe',
                        obscure: true,
                        controller: _passwordController,
                        keyboardType: TextInputType.visiblePassword,
                      ),
                      SizedBox(height: 18),
                      _buildPrimaryButton(
                        label: 'Suivant',
                        onPressed: _nextStep,
                      ),
                    ] else ...[
                      _buildInputField(
                        iconAsset: 'assets/icon/login.png',
                        hint: 'Confirmer le mot de passe',
                        obscure: true,
                        controller: _confirmPasswordController,
                        keyboardType: TextInputType.visiblePassword,
                      ),
                      SizedBox(height: 14),
                      _buildGenderSelector(),
                      SizedBox(height: 14),
                      _buildDateField(),
                      SizedBox(height: 18),
                      _buildPrimaryButton(
                        label: 'Cr\u00E9er un compte',
                        onPressed: _isLoading ? null : _register,
                        loading: _isLoading,
                      ),
                      SizedBox(height: 10),
                      TextButton(
                        onPressed: () => setState(() => _currentStep = 0),
                        child: Text(
                          'Retour',
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFFE0006C),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        Navigator.pushReplacementNamed(context, '/');
                      },
                      child: Text(
                        'D\u00E9j\u00E0 un compte ? Connexion',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFFE0006C),
                          fontWeight: FontWeight.w600,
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
  }

  Widget _buildStepIndicator() {
    final activeColor = Color(0xFFE0006C);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildDot(0, activeColor),
        SizedBox(width: 8),
        _buildDot(1, activeColor),
      ],
    );
  }

  Widget _buildDot(int index, Color activeColor) {
    final active = _currentStep == index;
    return AnimatedContainer(
      duration: Duration(milliseconds: 200),
      width: active ? 24 : 10,
      height: 10,
      decoration: BoxDecoration(
        color: active ? activeColor : activeColor.withOpacity(0.3),
        borderRadius: BorderRadius.circular(20),
      ),
    );
  }

  Widget _buildPrimaryButton({
    required String label,
    required VoidCallback? onPressed,
    bool loading = false,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        color: Color(0xFFE0006C),
        boxShadow: [
          BoxShadow(
            color: Color(0xFFE0006C).withOpacity(0.25),
            blurRadius: 10,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          padding: EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(30),
          ),
        ),
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
      ),
    );
  }

  Widget _buildGenderSelector() {
    return Row(
      children: [
        Expanded(
          child: _buildChoice(
            label: 'Femme',
            value: 'female',
          ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: _buildChoice(
            label: 'Homme',
            value: 'male',
          ),
        ),
      ],
    );
  }

  Widget _buildChoice({required String label, required String value}) {
    final selected = _selectedGender == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedGender = value),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? Color(0xFFE0006C) : Colors.white,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: selected ? Color(0xFFE0006C) : Color(0xFFF2B3C9),
            width: 2,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : Color(0xFFE0006C),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateField() {
    return GestureDetector(
      onTap: () => _selectDate(context),
      child: AbsorbPointer(
        child: _buildInputField(
          iconAsset: 'assets/icon/3917292.png',
          hint: 'Date de naissance',
          controller: _dateController,
          keyboardType: TextInputType.datetime,
        ),
      ),
    );
  }

  Widget _buildInputField({
    String? iconAsset,
    IconData? icon,
    required String hint,
    bool obscure = false,
    TextEditingController? controller,
    TextInputType? keyboardType,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Color(0xFFF2B3C9), width: 2),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Color(0xFFE0006C),
              shape: BoxShape.circle,
            ),
            child: iconAsset != null
                ? Padding(
                    padding: EdgeInsets.all(10),
                    child: Image.asset(
                      iconAsset,
                      color: Colors.white,
                      fit: BoxFit.contain,
                    ),
                  )
                : Icon(icon ?? Icons.circle, color: Colors.white, size: 22),
          ),
          SizedBox(width: 12),
          Expanded(
            child: TextField(
              obscureText: obscure,
              controller: controller,
              keyboardType: keyboardType,
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                fillColor: Colors.transparent,
                hintText: hint,
                hintStyle: TextStyle(color: Colors.grey[500]),
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

