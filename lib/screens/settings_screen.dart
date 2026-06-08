import 'package:flutter/material.dart';

import '../services/auth_service.dart';

import '../services/user_service.dart';



class SettingsScreen extends StatefulWidget {

  SettingsScreen({super.key});



  @override

  State<SettingsScreen> createState() => _SettingsScreenState();

}



class _SettingsScreenState extends State<SettingsScreen> {

  final _formKey = GlobalKey<FormState>();

  final _firstName = TextEditingController();

  final _lastName = TextEditingController();

  final _phone = TextEditingController();

  String _gender = 'female';

  bool _loading = true;



  @override

  void initState() {

    super.initState();

    _load();

  }



  Future<void> _load() async {

    final result = await AuthService.getProfile();

    if (result['success'] == true) {

      final data = result['data'];

      _firstName.text = data['first_name'] ?? '';

      _lastName.text = data['last_name'] ?? '';

      _phone.text = data['phone'] ?? '';

      _gender = data['gender'] ?? 'female';

    }

    setState(() => _loading = false);

  }



  Future<void> _save() async {

    if (!_formKey.currentState!.validate()) return;

    try {

      await UserService.updateProfile({

        'first_name': _firstName.text.trim(),

        'last_name': _lastName.text.trim(),

        'phone': _phone.text.trim(),

        'gender': _gender,

      });

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(content: Text('Profil mis ? jour.')),

        );

      }

    } catch (e) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(content: Text('Erreur: $e')),

        );

      }

    }

  }



  Future<void> _deactivate() async {

    try {

      await UserService.updateProfile({'is_active': false});

      await AuthService.logout();

      if (mounted) {

        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);

      }

    } catch (e) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(content: Text('Erreur: $e')),

        );

      }

    }

  }



  @override

  void dispose() {

    _firstName.dispose();

    _lastName.dispose();

    _phone.dispose();

    super.dispose();

  }



  @override

  Widget build(BuildContext context) {

    if (_loading) {

      return Scaffold(body: Center(child: CircularProgressIndicator()));

    }

    return Scaffold(

      appBar: AppBar(title: Text('Param?tres')),

      body: Padding(

        padding: EdgeInsets.all(16),

        child: Form(

          key: _formKey,

          child: ListView(

            children: [

              TextFormField(

                controller: _firstName,

                decoration: InputDecoration(labelText: 'Pr?nom'),

                validator: (v) => v == null || v.isEmpty ? 'Requis' : null,

              ),

              SizedBox(height: 12),

              TextFormField(

                controller: _lastName,

                decoration: InputDecoration(labelText: 'Nom'),

                validator: (v) => v == null || v.isEmpty ? 'Requis' : null,

              ),

              SizedBox(height: 12),

              TextFormField(

                controller: _phone,

                decoration: InputDecoration(labelText: 'T?l?phone'),

              ),

              SizedBox(height: 12),

              DropdownButtonFormField<String>(

                value: _gender,

                decoration: InputDecoration(labelText: 'Sexe'),

                items: [

                  DropdownMenuItem(value: 'female', child: Text('F?minin')),

                  DropdownMenuItem(value: 'male', child: Text('Masculin')),

                ],

                onChanged: (v) => setState(() => _gender = v ?? 'female'),

              ),

              SizedBox(height: 16),

              ElevatedButton(onPressed: _save, child: Text('Enregistrer')),

              SizedBox(height: 12),

              OutlinedButton(

                onPressed: _deactivate,

                style: OutlinedButton.styleFrom(foregroundColor: Colors.red),

                child: Text('D?sactiver mon compte'),

              ),

            ],

          ),

        ),

      ),

    );

  }

}
