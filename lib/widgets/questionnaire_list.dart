// / lib/widgets/questionnaire_list.dart

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import '../models/questionnaire.dart';

class QuestionnaireList extends StatefulWidget {
  final List<Questionnaire> questionnaires;

  final Future<void> Function() onRefresh;

  final Function(Questionnaire) onEdit;

  final Function(String) onDelete;

  final VoidCallback onAdd;

  final Function(Questionnaire) onSelect;

  QuestionnaireList({
    super.key,

    required this.questionnaires,

    required this.onRefresh,

    required this.onEdit,

    required this.onDelete,

    required this.onAdd,

    required this.onSelect,
  });

  @override
  State<QuestionnaireList> createState() => _QuestionnaireListState();
}

class _QuestionnaireListState extends State<QuestionnaireList> {
  String _searchQuery = '';

  String _selectedType = 'TOUS';

  final List<String> _types = [
    'TOUS',
    'LOVE',
    'PERSONALITY',
    'COMPATIBILITY',
    'OTHER',
  ];

  List<Questionnaire> get _filteredQuestionnaires {
    return widget.questionnaires.where((q) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          q.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          q.description.toLowerCase().contains(_searchQuery.toLowerCase());

      final matchesType =
          _selectedType == 'TOUS' || q.questionnaireType == _selectedType;

      return matchesSearch && matchesType;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filteredQuestionnaires = List<Questionnaire>.unmodifiable(
      _filteredQuestionnaires,
    );

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: widget.onAdd,

        backgroundColor: Colors.red,

        child: Icon(Icons.add, color: Colors.white),
      ),

      body: RefreshIndicator(
        onRefresh: widget.onRefresh,

        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.all(16),

              child: Column(
                children: [
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Rechercher un questionnaire...',

                      prefixIcon: Icon(Icons.search),

                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),

                    onChanged: (value) {
                      setState(() {
                        _searchQuery = value;
                      });
                    },
                  ),

                  SizedBox(height: 16),

                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,

                    child: Row(
                      children: _types.map((type) {
                        return Padding(
                          padding: EdgeInsets.only(right: 8),

                          child: ChoiceChip(
                            label: Text(type),

                            selected: _selectedType == type,

                            onSelected: (selected) {
                              setState(() {
                                _selectedType = type;
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: filteredQuestionnaires.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,

                        children: [
                          Icon(Icons.assignment, size: 60, color: Colors.grey),

                          SizedBox(height: 16),

                          Text(
                            'Aucun questionnaire trouvé',

                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: filteredQuestionnaires.length,

                      itemBuilder: (context, index) {
                        final questionnaire = filteredQuestionnaires[index];

                        return _QuestionnaireCard(
                          questionnaire: questionnaire,

                          onEdit: () => widget.onEdit(questionnaire),

                          onDelete: () => widget.onDelete(questionnaire.id),

                          onSelect: () => widget.onSelect(questionnaire),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuestionnaireCard extends StatelessWidget {
  final Questionnaire questionnaire;

  final VoidCallback onEdit;

  final VoidCallback onDelete;

  final VoidCallback onSelect;

  _QuestionnaireCard({
    required this.questionnaire,

    required this.onEdit,

    required this.onDelete,

    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),

      child: ListTile(
        onTap: onSelect,

        leading: CircleAvatar(
          backgroundColor: _getTypeColor(questionnaire.questionnaireType),

          child: Icon(
            _getTypeIcon(questionnaire.questionnaireType),

            color: Colors.white,
          ),
        ),

        title: Text(
          questionnaire.title,

          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              questionnaire.description.length > 100
                  ? '${questionnaire.description.substring(0, 100)}...'
                  : questionnaire.description,
            ),

            SizedBox(height: 4),

            Row(
              children: [
                Icon(Icons.category, size: 14, color: Colors.grey),

                SizedBox(width: 4),

                Text(
                  questionnaire.categoryName ?? questionnaire.category.name,

                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),

                Spacer(),

                Icon(
                  questionnaire.isActive ? Icons.check_circle : Icons.cancel,

                  size: 14,

                  color: questionnaire.isActive ? Colors.green : Colors.red,
                ),

                SizedBox(width: 4),

                Text(
                  questionnaire.isActive ? 'Actif' : 'Inactif',

                  style: TextStyle(
                    fontSize: 12,

                    color: questionnaire.isActive ? Colors.green : Colors.red,
                  ),
                ),
              ],
            ),
          ],
        ),

        trailing: PopupMenuButton(
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'edit',

              child: Row(
                children: [
                  Icon(Icons.edit, color: Colors.blue),

                  SizedBox(width: 8),

                  Text('Modifier'),
                ],
              ),
            ),

            PopupMenuItem(
              value: 'delete',

              child: Row(
                children: [
                  Icon(Icons.delete, color: Colors.red),

                  SizedBox(width: 8),

                  Text('Supprimer'),
                ],
              ),
            ),

            PopupMenuItem(
              value: 'duplicate',

              child: Row(
                children: [
                  Icon(Icons.copy, color: Colors.green),

                  SizedBox(width: 8),

                  Text('Dupliquer'),
                ],
              ),
            ),
          ],

          onSelected: (value) {
            if (value == 'edit') onEdit();

            if (value == 'delete') onDelete();

            if (value == 'duplicate') _duplicateQuestionnaire();
          },
        ),
      ),
    );
  }

  void _duplicateQuestionnaire() {
    // À implémenter avec QuestionnaireService.duplicateQuestionnaire
  }

  Color _getTypeColor(String type) {
    switch (type) {
      case 'LOVE':
        return AppColors.primary;

      case 'PERSONALITY':
        return Colors.blue;

      case 'COMPATIBILITY':
        return Colors.green;

      default:
        return Colors.grey;
    }
  }

  IconData _getTypeIcon(String type) {
    switch (type) {
      case 'LOVE':
        return Icons.favorite;

      case 'PERSONALITY':
        return Icons.psychology;

      case 'COMPATIBILITY':
        return Icons.people;

      default:
        return Icons.assignment;
    }
  }
}
