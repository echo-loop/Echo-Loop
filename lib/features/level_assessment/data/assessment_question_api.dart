import 'package:dio/dio.dart';

import '../domain/assessment_question.dart';

abstract interface class AssessmentQuestionRemoteDataSource {
  /// 随机取一道 [level] 的题目，排除 [excludedIds]；没有可用题目时返回 null。
  Future<AssessmentQuestion?> fetchNext({
    required QuestionLevel level,
    required String locale,
    required Set<String> excludedIds,
  });
}

class AssessmentQuestionApi implements AssessmentQuestionRemoteDataSource {
  const AssessmentQuestionApi(this._dio);

  final Dio _dio;

  @override
  Future<AssessmentQuestion?> fetchNext({
    required QuestionLevel level,
    required String locale,
    required Set<String> excludedIds,
  }) async {
    try {
      final response = await _dio.get<Object?>(
        '/api/v1/level-assessment/questions/next',
        queryParameters: {
          'level': level.apiValue,
          'locale': locale,
          if (excludedIds.isNotEmpty) 'exclude': excludedIds.join(','),
        },
      );
      final data = response.data;
      return AssessmentQuestion.fromJson(
        data is Map ? data['question'] : null,
        level,
      );
    } on DioException catch (error) {
      final data = error.response?.data;
      if (error.response?.statusCode == 404 &&
          data is Map &&
          data['code'] == 'no_available_questions') {
        return null;
      }
      rethrow;
    }
  }
}
