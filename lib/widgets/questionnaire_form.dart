// / lib/widgets/questionnaire_form.dart

import 'package:flutter/material.dart';

import '../models/questionnaire.dart';



class QuestionnaireForm extends StatefulWidget {

  final Questionnaire? questionnaire;

  final Future<void> Function(Questionnaire) onSave;

  final VoidCallback onCancel;
  final bool isSaving;



  QuestionnaireForm({

    super.key,

    this.questionnaire,
    this.isSaving = false,

    required this.onSave,

    required this.onCancel,

  });



  @override

  State<QuestionnaireForm> createState() => _QuestionnaireFormState();

}



class _QuestionnaireFormState extends State<QuestionnaireForm> {

  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();

  String _description = '';

  String _questionnaireType = '';

  Category? _category;

  bool _isActive = true;
  bool _submitting = false;



  @override

  void initState() {

    super.initState();

    if (widget.questionnaire != null) {

      _titleController.text = widget.questionnaire!.title;

      _description = widget.questionnaire!.description;

      _questionnaireType = widget.questionnaire!.questionnaireType;

      _category = widget.questionnaire!.category;

      _isActive = widget.questionnaire!.isActive;

    }

  }



  @override

  void dispose() {

    _titleController.dispose();

    super.dispose();

  }



  Future<void> _save() async {
    final busy = _submitting || widget.isSaving;
    if (busy) return;

    if (_formKey.currentState!.validate()) {

      final now = DateTime.now();

      final category = _category ??

          Category(

            id: 0,

            name: '',

            createdAt: now,

            updatedAt: now,

          );

      final questionnaire = Questionnaire(

        id: widget.questionnaire?.id ?? '',

        title: _titleController.text,

        description: _description,

        questionnaireType: _questionnaireType,

        category: category,

        isActive: _isActive,

        createdAt: widget.questionnaire?.createdAt ?? now,

        updatedAt: now,

      );

      setState(() => _submitting = true);
      try {
        await widget.onSave(questionnaire);
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }

    }

  }



  @override

  Widget build(BuildContext context) {
    final busy = _submitting || widget.isSaving;

    return Scaffold(

      appBar: AppBar(

        title: Text(

          widget.questionnaire == null

              ? 'Nouveau questionnaire'

              : 'Modifier le questionnaire',

        ),

        actions: [

          IconButton(

            icon: busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.save),

            onPressed: busy ? null : _save,

          ),

        ],

      ),

      body: SingleChildScrollView(

        padding: EdgeInsets.all(16),

        child: Form(

          key: _formKey,

          child: Column(

            children: [

              TextFormField(

                controller: _titleController,

                decoration: InputDecoration(

                  labelText: 'Titre du questionnaire',

                  border: OutlineInputBorder(),

                ),

                validator: (value) {

                  if (value == null || value.isEmpty) {

                    return 'Veuillez entrer un titre';

                  }

                  return null;

                },

              ),

              SizedBox(height: 32),

              Row(

                children: [

                  Expanded(

                    child: OutlinedButton(

                      onPressed: busy ? null : widget.onCancel,

                      child: Text('Annuler'),

                    ),

                  ),

                  SizedBox(width: 16),

                  Expanded(

                    child: ElevatedButton(

                      onPressed: busy ? null : _save,

                      style: ElevatedButton.styleFrom(

                        backgroundColor: Colors.red,

                      ),

                      child: busy
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Text('Enregistrer'),

                    ),

                  ),

                ],

              ),

            ],

          ),

        ),

      ),

    );

  }

}
