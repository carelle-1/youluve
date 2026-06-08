// / lib/widgets/loading_overlay.dart

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';



class LoadingOverlay {

  static OverlayEntry? _overlayEntry;

  

  static void show(BuildContext context, {String? message}) {

    if (_overlayEntry != null) return;

    

    _overlayEntry = OverlayEntry(

      builder: (context) => Material(

        color: Colors.black.withOpacity(0.5),

        child: Center(

          child: Container(

            padding: EdgeInsets.all(20),

            decoration: BoxDecoration(

              color: Colors.white,

              borderRadius: BorderRadius.circular(12),

            ),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              children: [

                CircularProgressIndicator(

                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),

                ),

                if (message != null) ...[

                  SizedBox(height: 16),

                  Text(

                    message,

                    style: TextStyle(

                      color: AppColors.primaryDark,

                      fontSize: 16,

                    ),

                  ),

                ],

              ],

            ),

          ),

        ),

      ),

    );

    

    Overlay.of(context).insert(_overlayEntry!);

  }

  

  static void hide() {

    _overlayEntry?.remove();

    _overlayEntry = null;

  }

}