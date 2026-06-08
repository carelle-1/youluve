import 'package:flutter/material.dart';



class GenderTheme {

  static Color femalePrimary = Color(0xFFE91E63);

  static Color malePrimary = Color(0xFF2196F3);



  static Color primaryForGender(String? gender) {

    if (gender == 'male') {

      return malePrimary;

    }

    return femalePrimary;

  }

}