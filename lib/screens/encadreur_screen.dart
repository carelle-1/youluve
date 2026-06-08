import 'package:flutter/material.dart';

import '../services/auth_service.dart';



class EncadreurScreen extends StatelessWidget {

  EncadreurScreen({super.key});



  @override

  Widget build(BuildContext context) {

    return Scaffold(

      appBar: AppBar(

        title: Text('Espace Encadreur'),

        backgroundColor: Colors.blue,

      ),

      body: Center(

        child: Column(

          mainAxisAlignment: MainAxisAlignment.center,

          children: [

            Icon(Icons.supervised_user_circle, size: 100, color: Colors.blue),

            SizedBox(height: 20),

            Text(

              'Espace encadreur',

              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),

            ),

            SizedBox(height: 40),

            ElevatedButton(

              onPressed: () async {

                await AuthService.logout();

                Navigator.pushNamedAndRemoveUntil(

                  context,

                  '/',

                  (route) => false,

                );

              },

              style: ElevatedButton.styleFrom(

                backgroundColor: Colors.blue,

                padding: EdgeInsets.symmetric(horizontal: 40, vertical: 16),

              ),

              child: Text('D?connexion'),

            ),

          ],

        ),

      ),

    );

  }

}
