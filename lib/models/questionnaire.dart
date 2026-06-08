// / lib/models/questionnaire.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/encoding_helper.dart';

DateTime _parseDate(dynamic value) {
  if (value == null) return DateTime.now();
  if (value is DateTime) return value;
  if (value is Timestamp) return value.toDate();

  if (value is String) {
    final parsed = DateTime.tryParse(value);

    if (parsed != null) return parsed;
  }
  return DateTime.now();
}

class Category {

  final int id;

  final String name;

  final String? description;

  final DateTime createdAt;

  final DateTime updatedAt;



  Category({

    required this.id,

    required this.name,

    this.description,

    required this.createdAt,

    required this.updatedAt,

  });



  factory Category.fromJson(Map<String, dynamic> json) {

    return Category(

      id: (json['id'] as num?)?.toInt() ?? 0,

      name: EncodingHelper.fixEncoding((json['name'] ?? '').toString()),

      description: json['description'] != null ? EncodingHelper.fixEncoding(json['description'].toString()) : null,

      createdAt: _parseDate(json['created_at']),

      updatedAt: _parseDate(json['updated_at']),

    );

  }



  Map<String, dynamic> toJson() {

    return {

      'name': name,

      'description': description,

    };

  }

}



class Questionnaire {

  final String id;

  final String title;

  final String description;

  final String questionnaireType;

  final Category category;

  final Map<String, dynamic>? createdBy;

  final bool isActive;

  final DateTime createdAt;

  final DateTime updatedAt;

  final List<Question>? questions;

  final String? categoryName;



  Questionnaire({

    required this.id,

    required this.title,

    required this.description,

    required this.questionnaireType,

    required this.category,

    this.createdBy,

    required this.isActive,

    required this.createdAt,

    required this.updatedAt,

    this.questions,

    this.categoryName,

  });



  factory Questionnaire.fromJson(Map<String, dynamic> json) {

    Category _parseCategory(dynamic value, String? categoryName) {

      if (value is Map<String, dynamic>) {

        return Category.fromJson(value);

      }

      if (value is int) {

        return Category(

          id: value,

          name: categoryName ?? '',

          description: null,

          createdAt: DateTime.now(),

          updatedAt: DateTime.now(),

        );

      }

      return Category(

        id: 0,

        name: categoryName ?? '',

        description: null,

        createdAt: DateTime.now(),

        updatedAt: DateTime.now(),

      );

    }



    return Questionnaire(

      id: (json['id'] ?? '').toString(),

      title: EncodingHelper.fixEncoding((json['title'] ?? '').toString()),

      description: EncodingHelper.fixEncoding((json['description'] ?? '').toString()),

      questionnaireType: (json['questionnaire_type'] ?? 'LOVE').toString(),

      category: _parseCategory(json['category'], json['category_name']?.toString()),

      createdBy: json['created_by'],

      isActive: json['is_active'] ?? true,

      createdAt: _parseDate(json['created_at']),

      updatedAt: _parseDate(json['updated_at']),

      questions: json['questions'] != null

          ? (json['questions'] as List).map((q) => Question.fromJson(q)).toList()

          : null,

      categoryName: EncodingHelper.fixEncoding(json['category_name']?.toString() ?? ''),

    );

  }



  Map<String, dynamic> toJson() {

    return {

      'title': title,

      'description': description,

      'questionnaire_type': questionnaireType,

      'category': category.id,

      'is_active': isActive,

    };

  }

}



class Question {

  final String id;

  final String questionnaireId;

  final String text;

  final String questionType;

  final int order;

  final bool isRequired;

  final DateTime createdAt;

  final DateTime updatedAt;

  final List<Choice>? choices;



  Question({

    required this.id,

    required this.questionnaireId,

    required this.text,

    required this.questionType,

    required this.order,

    required this.isRequired,

    required this.createdAt,

    required this.updatedAt,

    this.choices,

  });



  factory Question.fromJson(Map<String, dynamic> json) {

    return Question(

      id: (json['id'] ?? '').toString(),

      questionnaireId: (json['questionnaire'] ?? '').toString(),

      text: EncodingHelper.fixEncoding((json['text'] ?? '').toString()),

      questionType: (json['question_type'] ?? 'SINGLE_CHOICE').toString(),

      order: (json['order'] as num?)?.toInt() ?? 0,

      isRequired: json['is_required'] ?? true,

      createdAt: _parseDate(json['created_at']),

      updatedAt: _parseDate(json['updated_at']),

      choices: json['choices'] != null

          ? (json['choices'] as List).map((c) => Choice.fromJson(c)).toList()

          : null,

    );

  }



  Map<String, dynamic> toJson() {

    final data = <String, dynamic>{

      'questionnaire': questionnaireId,

      'text': text,

      'question_type': questionType,

      'order': order,

      'is_required': isRequired,

    };
    if (choices != null) {
      data['choices'] = choices!
          .map((c) => {
                'text': c.text,
                'value': c.value,
                'order': c.order,
              })
          .toList();
    }
    return data;

  }

}



class Choice {

  final String id;

  final String questionId;

  final String text;

  final int value;

  final int order;
  final bool isCustom;



  Choice({

    required this.id,

    required this.questionId,

    required this.text,

    required this.value,

    required this.order,
    this.isCustom = false,

  });


factory Choice.fromJson(Map<String, dynamic> json) {

  return Choice(

    id: (json['id'] ?? '').toString(),

    questionId: (json['question'] ?? '').toString(),

    text: EncodingHelper.fixEncoding((json['text'] ?? '').toString()),

    value: (json['value'] as num?)?.toInt() ?? 0,

    order: (json['order'] as num?)?.toInt() ?? 0,

    isCustom: json['is_custom'] == true,

  );

}



  Map<String, dynamic> toJson() {

    return {

      'question': questionId,

      'text': text,

      'value': value,

      'order': order,
      'is_custom': isCustom,

    };

  }

}
