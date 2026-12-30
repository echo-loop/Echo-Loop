import 'package:dio/dio.dart';

import '../domain/guided_lesson.dart';

abstract interface class GuidedLessonRemoteDataSource {
  /// 获取一道测评题的讲解；这道题没有讲解时返回 null。
  Future<GuidedLesson?> fetch({
    required String questionId,
    required String locale,
  });
}

class GuidedLessonApi implements GuidedLessonRemoteDataSource {
  const GuidedLessonApi(this._dio);

  final Dio _dio;

  @override
  Future<GuidedLesson?> fetch({
    required String questionId,
    required String locale,
  }) async {
    try {
      final response = await _dio.get<Object?>(
        '/api/v1/level-assessment/questions/'
        '${Uri.encodeComponent(questionId)}/lesson',
        queryParameters: {'locale': locale},
      );
      final data = response.data;
      return GuidedLesson.fromJson(data is Map ? data['lesson'] : null);
    } on DioException catch (error) {
      final data = error.response?.data;
      if (error.response?.statusCode == 404 &&
          data is Map &&
          data['code'] == 'lesson_not_available') {
        return null;
      }
      rethrow;
    }
  }
}
