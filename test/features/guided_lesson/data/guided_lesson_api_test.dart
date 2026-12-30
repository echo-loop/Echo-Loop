import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/guided_lesson/data/guided_lesson_api.dart';
import 'package:echo_loop/features/guided_lesson/domain/guided_lesson.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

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

void main() {
  Future<GuidedLesson?> fetch(_Adapter adapter) => GuidedLessonApi(
    Dio(BaseOptions(baseUrl: 'https://api.test'))..httpClientAdapter = adapter,
  ).fetch(questionId: 'q1', locale: 'zh');

  test('解析讲解，建议先听词数最多的意群', () async {
    final adapter = _Adapter(200, {'lesson': lessonJson()});
    final lesson = (await fetch(adapter))!;
    expect(
      adapter.request.path,
      '/api/v1/level-assessment/questions/q1/lesson',
    );
    expect(adapter.request.queryParameters, {'locale': 'zh'});
    expect(lesson.start, const Duration(seconds: 1));
    expect(lesson.senseGroups.last.end, const Duration(seconds: 6));
    expect(lesson.senseGroups.first.exampleTranslation, '如果便宜些，我就买了。');
    expect(lesson.analysis.vocabulary.single.term, 'have the nerve');
    expect(lesson.suggestedGroupIndex, 1);
    expect(lesson.fineSenseGroups, hasLength(3));
  });

  test('早期生成的讲解没有小意群，沿用大意群', () async {
    final json = lessonJson()..remove('fineSenseGroups');
    final lesson = (await fetch(_Adapter(200, {'lesson': json})))!;
    expect(lesson.fineSenseGroups, same(lesson.senseGroups));
  });

  test('没有讲解时返回 null；旧版后端没有此接口的 404 视为错误', () async {
    expect(
      await fetch(_Adapter(404, {'code': 'lesson_not_available'})),
      isNull,
    );
    await expectLater(
      fetch(_Adapter(404, '<html>')),
      throwsA(isA<DioException>()),
    );
  });

  test('内容残缺时报错，不会让用户困在无法完成的引导里', () async {
    for (final broken in <Map<String, dynamic>>[
      {'senseGroups': <Object>[]},
      {'fineSenseGroups': <Object>[]},
      {'grammar': <Object>[]},
      {'translation': ' '},
      {
        'sentence': {'text': 'Hi.', 'startMs': 5, 'endMs': 5},
      },
    ]) {
      await expectLater(
        fetch(
          _Adapter(200, {
            'lesson': {...lessonJson(), ...broken},
          }),
        ),
        throwsFormatException,
        reason: '$broken',
      );
    }
  });
}
