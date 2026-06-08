// / lib/widgets/question_editor.dart

import 'dart:async';

import 'package:flutter/material.dart';

import '../models/questionnaire.dart';
import '../services/questionnaire_service.dart';

class QuestionEditor extends StatefulWidget {
  final Questionnaire questionnaire;
  final Future<void> Function() onSave;
  final VoidCallback onBack;

  const QuestionEditor({
    super.key,
    required this.questionnaire,
    required this.onSave,
    required this.onBack,
  });

  @override
  State<QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<QuestionEditor> {
  List<Question> _questions = [];
  bool _isLoading = true;
  final Set<String> _deletingQuestionIds = <String>{};

  @override
  void initState() {
    super.initState();
    _loadQuestions();
  }

  Future<void> _loadQuestions() async {
    try {
      final questions = await QuestionnaireService.getQuestions(
        widget.questionnaire.id,
      );
      if (!mounted) return;
      setState(() {
        _questions = questions;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _addQuestion() async {
    final created = await showDialog<Question>(
      context: context,
      builder: (context) => QuestionFormDialog(
        questionnaireId: widget.questionnaire.id,
        defaultOrder: _questions.length,
      ),
    );
    if (created == null || !mounted) return;
    setState(() {
      _questions = [..._questions, created];
    });
    unawaited(widget.onSave());
  }

  Future<void> _editQuestion(Question question) async {
    final updated = await showDialog<Question>(
      context: context,
      builder: (context) => QuestionFormDialog(
        questionnaireId: widget.questionnaire.id,
        question: question,
        defaultOrder: question.order,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      final idx = _questions.indexWhere((q) => q.id == updated.id);
      if (idx >= 0) {
        _questions[idx] = updated;
      }
    });
    unawaited(widget.onSave());
  }

  Future<void> _deleteQuestion(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer la suppression'),
        content: const Text(
          'Êtes-vous sûr de vouloir supprimer cette question ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (_deletingQuestionIds.contains(id)) return;

    final removedIndex = _questions.indexWhere((q) => q.id == id);
    if (removedIndex < 0) return;
    final removed = _questions[removedIndex];

    setState(() {
      _deletingQuestionIds.add(id);
      _questions.removeAt(removedIndex);
    });

    try {
      await QuestionnaireService.deleteQuestion(
        id,
        questionnaireId: widget.questionnaire.id,
      );
      if (!mounted) return;
      unawaited(widget.onSave());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Question supprimée avec succès !'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _questions.insert(removedIndex, removed);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() {
          _deletingQuestionIds.remove(id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.questionnaire.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addQuestion,
        backgroundColor: Colors.red,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _questions.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.question_answer,
                    size: 60,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Aucune question',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _addQuestion,
                    child: const Text('Ajouter la première question'),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _questions.length,
              itemBuilder: (context, index) {
                final question = _questions[index];
                final deleting = _deletingQuestionIds.contains(question.id);
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    leading: CircleAvatar(child: Text('${index + 1}')),
                    title: Text(question.text),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, size: 20),
                          onPressed: deleting
                              ? null
                              : () => _editQuestion(question),
                        ),
                        IconButton(
                          icon: deleting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.delete,
                                  size: 20,
                                  color: Colors.red,
                                ),
                          onPressed: deleting
                              ? null
                              : () => _deleteQuestion(question.id),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class QuestionFormDialog extends StatefulWidget {
  final String questionnaireId;
  final Question? question;
  final int defaultOrder;

  const QuestionFormDialog({
    super.key,
    required this.questionnaireId,
    this.question,
    this.defaultOrder = 0,
  });

  @override
  State<QuestionFormDialog> createState() => _QuestionFormDialogState();
}

class _QuestionFormDialogState extends State<QuestionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _textController = TextEditingController();
  final List<TextEditingController> _choiceControllers = List.generate(
    4,
    (_) => TextEditingController(),
  );
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.question != null) {
      _textController.text = widget.question!.text;
      final choices = widget.question!.choices ?? [];
      for (var i = 0; i < _choiceControllers.length; i++) {
        if (i < choices.length) {
          _choiceControllers[i].text = choices[i].text;
        }
      }
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    for (final c in _choiceControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;

    for (final c in _choiceControllers) {
      if (c.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Veuillez remplir les 4 réponses.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final choices = List.generate(
        4,
        (i) => Choice(
          id: '',
          questionId: widget.question?.id ?? '',
          text: _choiceControllers[i].text.trim(),
          value: i + 1,
          order: i,
        ),
      );

      final question = Question(
        id: widget.question?.id ?? '',
        questionnaireId: widget.questionnaireId,
        text: _textController.text.trim(),
        questionType: 'SINGLE_CHOICE',
        order: widget.question?.order ?? widget.defaultOrder,
        isRequired: true,
        createdAt: widget.question?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
        choices: choices,
      );

      final Question savedQuestion;
      if (widget.question == null) {
        savedQuestion = await QuestionnaireService.createQuestion(question);
      } else {
        savedQuestion = await QuestionnaireService.updateQuestion(question);
      }

      if (!mounted) return;
      Navigator.pop(context, savedQuestion);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.question == null ? 'Nouvelle question' : 'Modifier la question',
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _textController,
                decoration: const InputDecoration(
                  labelText: 'Question',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Veuillez entrer la question';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              ...List.generate(
                4,
                (index) => Padding(
                  padding: EdgeInsets.only(bottom: index == 3 ? 0 : 12),
                  child: TextFormField(
                    controller: _choiceControllers[index],
                    decoration: InputDecoration(
                      labelText: 'Réponse ${index + 1}',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Veuillez entrer la réponse ${index + 1}';
                      }
                      return null;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Text('Enregistrer'),
        ),
      ],
    );
  }
}
