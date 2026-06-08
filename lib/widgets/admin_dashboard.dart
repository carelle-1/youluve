// / lib/widgets/admin_dashboard.dart

import 'package:flutter/material.dart';



class AdminDashboard extends StatelessWidget {

  final VoidCallback onManageQuestionnaires;

  final VoidCallback onManageUsers;

  final VoidCallback onViewAnalytics;

  final VoidCallback onSettings;
  final VoidCallback onManageInfos;



  AdminDashboard({

    super.key,

    required this.onManageQuestionnaires,

    required this.onManageUsers,

    required this.onViewAnalytics,

    required this.onSettings,

    required this.onManageInfos,

  });



  @override

  Widget build(BuildContext context) {

    return SingleChildScrollView(

      padding: EdgeInsets.all(20),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Text(

            'Tableau de bord Admin',

            style: TextStyle(

              fontSize: 24,

              fontWeight: FontWeight.bold,

              color: Colors.red,

            ),

          ),

          SizedBox(height: 20),

          GridView.count(

            shrinkWrap: true,

            physics: NeverScrollableScrollPhysics(),

            crossAxisCount: 2,

            crossAxisSpacing: 16,

            mainAxisSpacing: 16,

            children: [

              _buildDashboardCard(

                icon: Icons.assignment,

                title: 'Gérer les questionnaires',

                color: Colors.blue,

                onTap: onManageQuestionnaires,

              ),

              _buildDashboardCard(

                icon: Icons.people,

                title: 'Gérer les utilisateurs',

                color: Colors.green,

                onTap: onManageUsers,

              ),

              _buildDashboardCard(

                icon: Icons.analytics,

                title: 'Analytiques',

                color: Colors.purple,

                onTap: onViewAnalytics,

              ),

              _buildDashboardCard(

                icon: Icons.edit_note,

                title: 'Informations',

                color: Colors.teal,

                onTap: onManageInfos,

              ),

              _buildDashboardCard(

                icon: Icons.settings,

                title: 'Paramètres',

                color: Colors.orange,

                onTap: onSettings,

              ),

            ],

          ),

          SizedBox(height: 30),

          Card(

            child: Padding(

              padding: EdgeInsets.all(16),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Text(

                    'Statistiques rapides',

                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),

                  ),

                  SizedBox(height: 16),

                  Row(

                    mainAxisAlignment: MainAxisAlignment.spaceAround,

                    children: [

                      _StatItem(count: '12', label: 'Questionnaires'),

                      _StatItem(count: '145', label: 'Questions'),

                      _StatItem(count: '2.4K', label: 'Réponses'),

                    ],

                  ),

                ],

              ),

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildDashboardCard({

    required IconData icon,

    required String title,

    required Color color,

    required VoidCallback onTap,

  }) {

    return GestureDetector(

      onTap: onTap,

      child: Card(

        elevation: 4,

        child: Padding(

          padding: EdgeInsets.all(16),

          child: Column(

            mainAxisAlignment: MainAxisAlignment.center,

            children: [

              Icon(icon, size: 40, color: color),

              SizedBox(height: 10),

              Text(

                title,

                textAlign: TextAlign.center,

                style: TextStyle(

                  fontWeight: FontWeight.bold,

                  fontSize: 14,

                ),

              ),

            ],

          ),

        ),

      ),

    );

  }

}



class _StatItem extends StatelessWidget {

  final String count;

  final String label;



  _StatItem({

    required this.count,

    required this.label,

  });



  @override

  Widget build(BuildContext context) {

    return Column(

      children: [

        Text(

          count,

          style: TextStyle(

            fontSize: 24,

            fontWeight: FontWeight.bold,

            color: Colors.red,

          ),

        ),

        SizedBox(height: 4),

        Text(

          label,

          style: TextStyle(fontSize: 12, color: Colors.grey),

        ),

      ],

    );

  }

}

