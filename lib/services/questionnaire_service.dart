import 'dart:convert';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

import '../config/endpoints.dart';
import '../models/questionnaire.dart';
import '../services/auth_service.dart';

class QuestionnaireService {
  static const Duration _requestTimeout = Duration(seconds: 8);
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _qCol =>
      _db.collection('questionnaires');
  static CollectionReference<Map<String, dynamic>> get _catCol =>
      _db.collection('categories');

  static Future<String> _getToken() async {
    final token = await ApiService.getAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('Aucun token d\'accès');
    }
    return token;
  }

  static String _iso(dynamic value) {
    if (value == null) return DateTime.now().toIso8601String();
    if (value is Timestamp) return value.toDate().toIso8601String();
    return value.toString();
  }

  static Category _categoryFrom(dynamic raw, {String fallbackName = ''}) {
    if (raw is Map<String, dynamic>) {
      return Category(
        id: (raw['id'] as num?)?.toInt() ?? 0,
        name: (raw['name'] ?? fallbackName).toString(),
        description: raw['description']?.toString(),
        createdAt: raw['created_at'] is Timestamp
            ? (raw['created_at'] as Timestamp).toDate()
            : DateTime.now(),
        updatedAt: raw['updated_at'] is Timestamp
            ? (raw['updated_at'] as Timestamp).toDate()
            : DateTime.now(),
      );
    }
    return Category(
      id: 0,
      name: fallbackName,
      description: null,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  static Questionnaire _questionnaireFromData(
    String id,
    Map<String, dynamic> data,
  ) {
    final category = _categoryFrom(
      data['category'],
      fallbackName: (data['category_name'] ?? '').toString(),
    );
    final questions = (data['questions'] as List? ?? []).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return Question.fromJson({
        'id': (m['id'] ?? '').toString(),
        'questionnaire': id,
        ...m,
        'created_at': _iso(m['created_at']),
        'updated_at': _iso(m['updated_at']),
      });
    }).toList();

    return Questionnaire(
      id: id,
      title: (data['title'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      questionnaireType: (data['questionnaire_type'] ?? 'LOVE').toString(),
      category: category,
      createdBy: (data['created_by'] as Map?)?.cast<String, dynamic>(),
      isActive: data['is_active'] != false,
      createdAt: data['created_at'] is Timestamp
          ? (data['created_at'] as Timestamp).toDate()
          : DateTime.now(),
      updatedAt: data['updated_at'] is Timestamp
          ? (data['updated_at'] as Timestamp).toDate()
          : DateTime.now(),
      questions: questions,
      categoryName: category.name,
    );
  }

  static Questionnaire _questionnaireFromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) => _questionnaireFromData(doc.id, doc.data());

  static Future<List<Questionnaire>> _getFirestoreQuestionnaires() async {
    final docs = await _qCol.get();
    return docs.docs.map(_questionnaireFromDoc).toList();
  }

  static Future<void> _mirrorToFirestore(Questionnaire q) async {
    if (q.id.trim().isEmpty) return;
    final docRef = _qCol.doc(q.id);
    await docRef.set({
      'id': q.id,
      'title': q.title,
      'description': q.description,
      'questionnaire_type': q.questionnaireType.isEmpty
          ? 'LOVE'
          : q.questionnaireType,
      'category': {
        'id': q.category.id,
        'name': q.category.name,
        'description': q.category.description,
      },
      'category_name': q.categoryName ?? q.category.name,
      'is_active': q.isActive,
      'updated_at': FieldValue.serverTimestamp(),
      'created_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<void> _syncQuestionsToParent(String questionnaireId) async {
    final qRef = _qCol.doc(questionnaireId);
    final sub = await qRef.collection('questions').orderBy('order').get();
    final list = sub.docs.map((d) {
      final m = d.data();
      return {
        'id': d.id,
        'text': (m['text'] ?? '').toString(),
        'question_type': (m['question_type'] ?? 'SINGLE_CHOICE').toString(),
        'order': (m['order'] as num?)?.toInt() ?? 0,
        'is_required': m['is_required'] != false,
        'choices': (m['choices'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        'created_at': m['created_at'] ?? FieldValue.serverTimestamp(),
        'updated_at': m['updated_at'] ?? FieldValue.serverTimestamp(),
      };
    }).toList();
    await qRef.set({
      'questions': list,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<List<Category>> getCategories() async {
    try {
      final token = await _getToken();
      final response = await http
          .get(
            Uri.parse(Endpoints.categories),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return (data as List).map((c) => Category.fromJson(c)).toList();
      }
    } catch (_) {}

    final docs = await _catCol.get();
    if (docs.docs.isEmpty) {
      return [
        Category(
          id: 0,
          name: 'Général',
          description: null,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];
    }
    return docs.docs.map((d) {
      final m = d.data();
      return Category(
        id: (m['id'] as num?)?.toInt() ?? 0,
        name: (m['name'] ?? '').toString(),
        description: m['description']?.toString(),
        createdAt: m['created_at'] is Timestamp
            ? (m['created_at'] as Timestamp).toDate()
            : DateTime.now(),
        updatedAt: m['updated_at'] is Timestamp
            ? (m['updated_at'] as Timestamp).toDate()
            : DateTime.now(),
      );
    }).toList();
  }

  static Future<List<Questionnaire>> getQuestionnaires({
    String? search,
    String? type,
    int? categoryId,
  }) async {
    final merged = <String, Questionnaire>{};

    try {
      final local = await _getFirestoreQuestionnaires();
      for (final q in local) {
        if (q.id.isNotEmpty) {
          merged[q.id] = q;
        }
      }
    } catch (_) {}

    try {
      final token = await _getToken();
      Uri uri = Uri.parse(Endpoints.questionnaires);
      final queryParams = <String, String>{};
      if (search != null && search.isNotEmpty) queryParams['search'] = search;
      if (type != null && type.isNotEmpty) {
        queryParams['questionnaire_type'] = type;
      }
      if (categoryId != null) queryParams['category'] = categoryId.toString();
      if (queryParams.isNotEmpty) {
        uri = uri.replace(queryParameters: queryParams);
      }
      final response = await http
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final remote = (data as List)
            .map((q) => Questionnaire.fromJson(q))
            .toList();
        for (final q in remote) {
          if (q.id.isNotEmpty) {
            merged[q.id] = q;
          }
        }
      }
    } catch (_) {}

    var list = merged.values.toList();
    if (search != null && search.trim().isNotEmpty) {
      final q = search.toLowerCase().trim();
      list = list
          .where(
            (e) =>
                e.title.toLowerCase().contains(q) ||
                e.description.toLowerCase().contains(q),
          )
          .toList();
    }
    if (type != null && type.trim().isNotEmpty) {
      list = list.where((e) => e.questionnaireType == type).toList();
    }
    if (categoryId != null && categoryId > 0) {
      list = list.where((e) => e.category.id == categoryId).toList();
    }
    return list;
  }

  static Future<Questionnaire> createQuestionnaire(
    Questionnaire questionnaire,
  ) async {
    try {
      final token = await _getToken();
      final payload = <String, dynamic>{
        'title': questionnaire.title,
        'is_active': questionnaire.isActive,
      };
      if (questionnaire.description.trim().isNotEmpty) {
        payload['description'] = questionnaire.description;
      }
      if (questionnaire.questionnaireType.trim().isNotEmpty) {
        payload['questionnaire_type'] = questionnaire.questionnaireType;
      }
      if (questionnaire.category.id > 0) {
        payload['category'] = questionnaire.category.id;
      }
      final response = await http
          .post(
            Uri.parse(Endpoints.questionnaires),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 201) {
        final created = Questionnaire.fromJson(jsonDecode(response.body));
        await _mirrorToFirestore(created);
        return created;
      }
    } catch (_) {}

    final docRef = questionnaire.id.isNotEmpty
        ? _qCol.doc(questionnaire.id)
        : _qCol.doc();
    await docRef.set({
      'id': docRef.id,
      'title': questionnaire.title,
      'description': questionnaire.description,
      'questionnaire_type': questionnaire.questionnaireType.isEmpty
          ? 'LOVE'
          : questionnaire.questionnaireType,
      'category': {
        'id': questionnaire.category.id,
        'name': questionnaire.category.name,
        'description': questionnaire.category.description,
      },
      'category_name': questionnaire.category.name,
      'is_active': questionnaire.isActive,
      'questions': <Map<String, dynamic>>[],
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final created = await docRef.get();
    return _questionnaireFromData(created.id, created.data() ?? {});
  }

  static Future<Questionnaire> updateQuestionnaire(
    Questionnaire questionnaire,
  ) async {
    try {
      final token = await _getToken();
      final payload = <String, dynamic>{
        'title': questionnaire.title,
        'is_active': questionnaire.isActive,
      };
      if (questionnaire.description.trim().isNotEmpty) {
        payload['description'] = questionnaire.description;
      }
      if (questionnaire.questionnaireType.trim().isNotEmpty) {
        payload['questionnaire_type'] = questionnaire.questionnaireType;
      }
      if (questionnaire.category.id > 0) {
        payload['category'] = questionnaire.category.id;
      }
      final response = await http
          .patch(
            Uri.parse('${Endpoints.questionnaires}${questionnaire.id}/'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) {
        final updated = Questionnaire.fromJson(jsonDecode(response.body));
        await _mirrorToFirestore(updated);
        return updated;
      }
    } catch (_) {}

    final docRef = _qCol.doc(questionnaire.id);
    await docRef.set({
      'title': questionnaire.title,
      'description': questionnaire.description,
      'questionnaire_type': questionnaire.questionnaireType,
      'category': {
        'id': questionnaire.category.id,
        'name': questionnaire.category.name,
        'description': questionnaire.category.description,
      },
      'category_name': questionnaire.category.name,
      'is_active': questionnaire.isActive,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final updated = await docRef.get();
    return Questionnaire(
      id: updated.id,
      title: (updated.data()?['title'] ?? '').toString(),
      description: (updated.data()?['description'] ?? '').toString(),
      questionnaireType: (updated.data()?['questionnaire_type'] ?? 'LOVE')
          .toString(),
      category: _categoryFrom(updated.data()?['category']),
      isActive: updated.data()?['is_active'] != false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      createdBy: (updated.data()?['created_by'] as Map?)
          ?.cast<String, dynamic>(),
      questions: null,
      categoryName: (updated.data()?['category_name'] ?? '').toString(),
    );
  }

  static Future<void> deleteQuestionnaire(String id) async {
    try {
      final token = await _getToken();
      final response = await http
          .delete(
            Uri.parse('${Endpoints.questionnaires}$id/'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 204) {
        try {
          await _qCol.doc(id).delete();
        } catch (_) {}
        return;
      }
    } catch (_) {}
    await _qCol.doc(id).delete();
  }

  static Future<List<Question>> getQuestions(String questionnaireId) async {
    try {
      final token = await _getToken();
      final response = await http
          .get(
            Uri.parse('${Endpoints.questions}?questionnaire=$questionnaireId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return (data as List).map((q) => Question.fromJson(q)).toList();
      }
    } catch (_) {}

    final qRef = _qCol.doc(questionnaireId);
    final docs = await qRef.collection('questions').orderBy('order').get();
    if (docs.docs.isNotEmpty) {
      return docs.docs
          .map(
            (d) => Question.fromJson({
              ...d.data(),
              'id': d.id,
              'questionnaire': questionnaireId,
              'created_at': _iso(d.data()['created_at']),
              'updated_at': _iso(d.data()['updated_at']),
            }),
          )
          .toList();
    }
    final parent = await qRef.get();
    final list = (parent.data()?['questions'] as List? ?? []);
    return list
        .map(
          (e) => Question.fromJson({
            ...Map<String, dynamic>.from(e as Map),
            'questionnaire': questionnaireId,
            'created_at': _iso((e)['created_at']),
            'updated_at': _iso((e)['updated_at']),
          }),
        )
        .toList();
  }

  static Future<List<Question>> getAllQuestions() async {
    final q = await getQuestionnaires();
    return q.expand((e) => e.questions ?? const <Question>[]).toList();
  }

  static Future<Question> createQuestion(Question question) async {
    try {
      final token = await _getToken();
      final response = await http
          .post(
            Uri.parse(Endpoints.questions),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(question.toJson()),
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 201) {
        return Question.fromJson(jsonDecode(response.body));
      }
    } catch (_) {}

    final qRef = _qCol.doc(question.questionnaireId);
    final docRef = question.id.isNotEmpty
        ? qRef.collection('questions').doc(question.id)
        : qRef.collection('questions').doc();
    await docRef.set({
      'id': docRef.id,
      'questionnaire': question.questionnaireId,
      'text': question.text,
      'question_type': question.questionType,
      'order': question.order,
      'is_required': question.isRequired,
      'choices': (question.choices ?? const <Choice>[])
          .map((c) => c.toJson())
          .toList(),
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _syncQuestionsToParent(question.questionnaireId);
    final created = await docRef.get();
    return Question.fromJson({
      ...?created.data(),
      'id': docRef.id,
      'questionnaire': question.questionnaireId,
      'created_at': _iso(created.data()?['created_at']),
      'updated_at': _iso(created.data()?['updated_at']),
    });
  }

  static Future<Question> updateQuestion(Question question) async {
    try {
      final token = await _getToken();
      final response = await http
          .put(
            Uri.parse('${Endpoints.questions}${question.id}/'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(question.toJson()),
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) {
        return Question.fromJson(jsonDecode(response.body));
      }
    } catch (_) {}

    final docRef = _qCol
        .doc(question.questionnaireId)
        .collection('questions')
        .doc(question.id);
    await docRef.set({
      'id': question.id,
      'questionnaire': question.questionnaireId,
      'text': question.text,
      'question_type': question.questionType,
      'order': question.order,
      'is_required': question.isRequired,
      'choices': (question.choices ?? const <Choice>[])
          .map((c) => c.toJson())
          .toList(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _syncQuestionsToParent(question.questionnaireId);
    final updated = await docRef.get();
    return Question.fromJson({
      ...?updated.data(),
      'id': question.id,
      'questionnaire': question.questionnaireId,
      'created_at': _iso(updated.data()?['created_at']),
      'updated_at': _iso(updated.data()?['updated_at']),
    });
  }

  static Future<void> _removeQuestionFromParent(
    String questionnaireId,
    String id,
  ) async {
    final parentRef = _qCol.doc(questionnaireId);
    final snap = await parentRef.get();
    final data = snap.data();
    if (data == null) return;
    final list = (data['questions'] as List? ?? []);
    final filtered = list.where((raw) {
      final map = Map<String, dynamic>.from(raw as Map);
      return (map['id']?.toString() ?? '') != id;
    }).toList();
    await parentRef.set({
      'questions': filtered,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<void> deleteQuestion(
    String id, {
    String? questionnaireId,
  }) async {
    try {
      final token = await _getToken();
      final response = await http
          .delete(
            Uri.parse('${Endpoints.questions}$id/'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 204) {
        if (questionnaireId != null && questionnaireId.isNotEmpty) {
          try {
            await _qCol
                .doc(questionnaireId)
                .collection('questions')
                .doc(id)
                .delete();
          } catch (_) {}
          try {
            await _removeQuestionFromParent(questionnaireId, id);
          } catch (_) {}
        }
        return;
      }
    } catch (_) {}

    if (questionnaireId != null && questionnaireId.isNotEmpty) {
      try {
        await _qCol
            .doc(questionnaireId)
            .collection('questions')
            .doc(id)
            .delete();
      } catch (_) {}
      try {
        await _removeQuestionFromParent(questionnaireId, id);
      } catch (_) {}
      try {
        await _syncQuestionsToParent(questionnaireId);
      } catch (_) {}
      return;
    }

    final numericId = int.tryParse(id);
    final queries = <Future<QuerySnapshot<Map<String, dynamic>>>>[
      _db
          .collectionGroup('questions')
          .where('id', isEqualTo: id)
          .limit(1)
          .get(),
      if (numericId != null)
        _db
            .collectionGroup('questions')
            .where('id', isEqualTo: numericId)
            .limit(1)
            .get(),
    ];
    for (final q in queries) {
      final result = await q;
      if (result.docs.isNotEmpty) {
        final doc = result.docs.first;
        final parentId = doc.reference.parent.parent?.id;
        await doc.reference.delete();
        if (parentId != null) {
          await _syncQuestionsToParent(parentId);
          await _removeQuestionFromParent(parentId, id);
        }
        return;
      }
    }
  }

  static Future<Choice> createChoice(Choice choice) async {
    return choice;
  }

  static Future<void> deleteChoice(String id) async {}

  static Future<Questionnaire> duplicateQuestionnaire(String id) async {
    try {
      final token = await _getToken();
      final response = await http
          .post(
            Uri.parse('${Endpoints.questionnaires}$id/duplicate/'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 201) {
        return Questionnaire.fromJson(jsonDecode(response.body));
      }
    } catch (_) {}

    final source = await _qCol.doc(id).get();
    if (!source.exists || source.data() == null) {
      throw Exception('Questionnaire introuvable');
    }
    final data = Map<String, dynamic>.from(source.data()!);
    final newRef = _qCol.doc();
    data['title'] = '${(data['title'] ?? '').toString()} (copie)';
    data['created_at'] = FieldValue.serverTimestamp();
    data['updated_at'] = FieldValue.serverTimestamp();
    data['id'] = newRef.id;
    await newRef.set(data);
    final created = await newRef.get();
    return Questionnaire(
      id: created.id,
      title: (created.data()?['title'] ?? '').toString(),
      description: (created.data()?['description'] ?? '').toString(),
      questionnaireType: (created.data()?['questionnaire_type'] ?? 'LOVE')
          .toString(),
      category: _categoryFrom(created.data()?['category']),
      isActive: created.data()?['is_active'] != false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      createdBy: (created.data()?['created_by'] as Map?)
          ?.cast<String, dynamic>(),
      questions: null,
      categoryName: (created.data()?['category_name'] ?? '').toString(),
    );
  }
}
