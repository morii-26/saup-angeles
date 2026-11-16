class GuidanceAnswerModel {
  final String question;
  final bool answer;

  const GuidanceAnswerModel({
    required this.question,
    required this.answer,
  });

  factory GuidanceAnswerModel.fromMap(
    Map<String, dynamic> map,
  ) {
    return GuidanceAnswerModel(
      question: map['question'] as String? ?? '',
      answer: map['answer'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'question': question,
      'answer': answer,
    };
  }

  GuidanceAnswerModel copyWith({
    String? question,
    bool? answer,
  }) {
    return GuidanceAnswerModel(
      question: question ?? this.question,
      answer: answer ?? this.answer,
    );
  }
}