import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

import '../services/user_service.dart';



class CustomQuestionsScreen extends StatefulWidget {

  final int? userId;

  CustomQuestionsScreen({super.key, this.userId});



  @override

  State<CustomQuestionsScreen> createState() => _CustomQuestionsScreenState();

}



class _CustomQuestionsScreenState extends State<CustomQuestionsScreen> {

  bool _loading = true;

  final List<Map<String, dynamic>> _items = [];



  @override

  void initState() {

    super.initState();

    _load();

  }



  Future<void> _load() async {

    try {

      final list = await UserService.getCustomQuestions();

      _items

        ..clear()

        ..addAll(list.map((e) => {

              'id': e['id'],

              'question_text': (e['question_text'] ?? '').toString(),

              'answer_text': (e['answer_text'] ?? '').toString(),

            }));

    } catch (_) {}

    if (mounted) {

      setState(() => _loading = false);

    }

  }



  Future<void> _addOrEdit({int? index}) async {

    final questionCtrl = TextEditingController(

      text: index != null ? (_items[index]['question_text'] ?? '') : '',

    );

    final answerCtrl = TextEditingController(

      text: index != null ? (_items[index]['answer_text'] ?? '') : '',

    );

    final ok = await showDialog<bool>(

      context: context,

      builder: (_) => AlertDialog(

        title: Text(index == null ? 'Nouvelle question' : 'Modifier la question'),

        content: SingleChildScrollView(

          child: Column(

            mainAxisSize: MainAxisSize.min,

            children: [

              TextField(

                controller: questionCtrl,

                decoration: InputDecoration(

                  labelText: 'Question',

                  hintText: 'Ex: Quelle est ta couleur preferee ?',

                ),

                maxLines: 2,

              ),

              SizedBox(height: 12),

              TextField(

                controller: answerCtrl,

                decoration: InputDecoration(

                  labelText: 'Reponse',

                  hintText: 'Ex: Bleu',

                ),

                maxLines: 3,

              ),

            ],

          ),

        ),

        actions: [

          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Annuler')),

          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: Text('Enregistrer')),

        ],

      ),

    );

    if (ok != true) return;

    final q = questionCtrl.text.trim();

    final a = answerCtrl.text.trim();

    if (q.isEmpty || a.isEmpty) {

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(

        SnackBar(

          content: Text('Question et reponse sont obligatoires.'),

          backgroundColor: Colors.orange,

        ),

      );

      return;

    }

    try {

      if (index == null) {

        final created = await UserService.createCustomQuestion(

          questionText: q,

          answerText: a,

        );

        setState(() {

          _items.add({

            'id': created['id'],

            'question_text': (created['question_text'] ?? '').toString(),

            'answer_text': (created['answer_text'] ?? '').toString(),

          });

        });

      } else {

        final id = (_items[index]['id'] as num?)?.toInt();

        if (id != null) {

          final updated = await UserService.updateCustomQuestion(

            id: id,

            questionText: q,

            answerText: a,

          );

          setState(() {

            _items[index] = {

              'id': updated['id'],

              'question_text': (updated['question_text'] ?? '').toString(),

              'answer_text': (updated['answer_text'] ?? '').toString(),

            };

          });

        }

      }

    } catch (_) {

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(

        SnackBar(

          content: Text('Erreur lors de l\'enregistrement.'),

          backgroundColor: Colors.red,

        ),

      );

    }

  }



  Future<void> _remove(int index) async {

    final id = (_items[index]['id'] as num?)?.toInt();

    if (id == null) return;

    try {

      await UserService.deleteCustomQuestion(id);

      setState(() => _items.removeAt(index));

    } catch (_) {

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(

        SnackBar(

          content: Text('Erreur lors de la suppression.'),

          backgroundColor: Colors.red,

        ),

      );

    }

  }



  @override

  Widget build(BuildContext context) {

    if (_loading) {

      return Scaffold(

        body: Center(child: CircularProgressIndicator()),

      );

    }



    return Scaffold(

      appBar: AppBar(

        title: Text('Mes questions'),

        backgroundColor: AppColors.primary,

        foregroundColor: Colors.white,

      ),

      body: _items.isEmpty

          ? Center(

              child: Padding(

                padding: EdgeInsets.all(24),

                child: Column(

                  mainAxisAlignment: MainAxisAlignment.center,

                  children: [

                    Icon(Icons.question_answer, size: 64, color: Colors.grey[300]),

                    SizedBox(height: 16),

                    Text(

                      'Aucune question personnalis?e',

                      style: TextStyle(

                        fontSize: 18,

                        fontWeight: FontWeight.w600,

                        color: AppColors.primaryDark,

                      ),

                    ),

                    SizedBox(height: 8),

                    Text(

                      'Ajoutez vos propres questions et reponses.',

                      textAlign: TextAlign.center,

                      style: TextStyle(color: Colors.black54),

                    ),

                  ],

                ),

              ),

            )

          : ListView.separated(

              padding: EdgeInsets.all(16),

              itemCount: _items.length,

              separatorBuilder: (_, __) => SizedBox(height: 12),

              itemBuilder: (context, index) {

                final item = _items[index];

                return Card(

                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),

                  child: ListTile(

                    title: Text(item['question_text'] ?? ''),

                    subtitle: Text(item['answer_text'] ?? ''),

                    trailing: PopupMenuButton<String>(

                      onSelected: (value) {

                        if (value == 'edit') {

                          _addOrEdit(index: index);

                        } else if (value == 'delete') {

                          _remove(index);

                        }

                      },

                      itemBuilder: (_) => [

                        PopupMenuItem(value: 'edit', child: Text('Modifier')),

                        PopupMenuItem(value: 'delete', child: Text('Supprimer')),

                      ],

                    ),

                  ),

                );

              },

            ),

      floatingActionButton: FloatingActionButton(

        onPressed: () => _addOrEdit(),

        backgroundColor: AppColors.primary,

        child: Icon(Icons.add, color: Colors.white),

      ),

    );

  }

}
