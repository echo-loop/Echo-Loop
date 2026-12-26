import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/level_assessment/data/assessment_question_api.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  final int status;
  final Object body;
  late RequestOptions request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _question = {
  'id': 'q1',
  'level': 'B1',
  'audioUrl': 'https://cdn.test/q1.m4a',
  'audioUrlChina': null,
  'durationMs': 8000,
  'text': '他要去哪里？',
  'options': ['学校', '车站', '公司'],
  'correctOption': 2,
  'discrimination': 1.7,
  'difficulty': 2,
  'guessing': 0.25,
};

void main() {
  Future<AssessmentQuestion?> fetch(_Adapter adapter) =>
      AssessmentQuestionApi(
        Dio(BaseOptions(baseUrl: 'https://api.test'))
          ..httpClientAdapter = adapter,
      ).fetchNext(
        level: QuestionLevel.b1,
        locale: 'zh-CN',
        excludedIds: {'a', 'b'},
      );

  test('解析题目并传递等级、语言和排除的题目', () async {
    final adapter = _Adapter(200, {'question': _question});
    final question = (await fetch(adapter))!;
    expect(question.correctOption, 2);
    expect(question.parameters.difficulty, 2);
    expect(question.audioUrlChina, isNull);
    expect(adapter.request.queryParameters, {
      'level': 'B1',
      'locale': 'zh-CN',
      'exclude': 'a,b',
    });
  });

  test('没有可用题目时返回 null，其他 404 视为错误', () async {
    expect(
      await fetch(_Adapter(404, {'code': 'no_available_questions'})),
      isNull,
    );
    await expectLater(
      fetch(_Adapter(404, {'code': 'not_found'})),
      throwsA(isA<DioException>()),
    );
  });

  test('题目内容不完整时报错，不会显示给用户', () async {
    for (final broken in [
      {
        ..._question,
        'options': ['学校', '车站'],
      },
      {..._question, 'correctOption': 3},
      {..._question, 'audioUrl': ''},
      {..._question, 'guessing': 1},
    ]) {
      await expectLater(
        fetch(_Adapter(200, {'question': broken})),
        throwsFormatException,
      );
    }
  });
}
