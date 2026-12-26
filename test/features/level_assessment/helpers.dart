import 'package:echo_loop/features/level_assessment/data/assessment_question_api.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:echo_loop/services/reliable_http_downloader.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:dio/dio.dart';
import 'package:mocktail/mocktail.dart';

/// 每级 [perLevel] 道题，按顺序返回第一道未排除的题，正确选项都是第一个。
class FakeQuestionApi implements AssessmentQuestionRemoteDataSource {
  FakeQuestionApi({this.perLevel = 30});

  final int perLevel;
  bool isOffline = false;
  final requests = <({QuestionLevel level, Set<String> excluded})>[];

  @override
  Future<AssessmentQuestion?> fetchNext({
    required QuestionLevel level,
    required String locale,
    required Set<String> excludedIds,
  }) async {
    requests.add((level: level, excluded: excludedIds));
    if (isOffline) throw Exception('offline');
    for (var i = 0; i < perLevel; i++) {
      final id = '${level.apiValue}-$i';
      if (!excludedIds.contains(id)) return questionOf(level, id);
    }
    return null;
  }
}

AssessmentQuestion questionOf(QuestionLevel level, String id) =>
    AssessmentQuestion(
      id: id,
      level: level,
      audioUrl: Uri.parse('https://global.test/$id.m4a'),
      audioUrlChina: Uri.parse('https://china.test/$id.m4a'),
      text: '题目 $id',
      options: const ['选项一', '选项二', '选项三'],
      correctOption: 0,
      parameters: ItemParameters(difficulty: level.defaultDifficulty),
    );

/// 只记录地址，不写文件；[failingHosts] 中的线路下载失败。
class FakeDownloader implements ReliableHttpDownloader {
  final uris = <Uri>[];
  final failingHosts = <String>{};

  @override
  Future<ReliableDownloadResult> download({
    required Uri uri,
    required String savePath,
    Map<String, String> headers = const <String, String>{},
    int? expectedSize,
    String? identityKey,
    bool allowResume = true,
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    uris.add(uri);
    if (failingHosts.contains(uri.host)) {
      throw const ReliableDownloadException('线路不可用');
    }
    return ReliableDownloadResult(
      savePath: savePath,
      bytesWritten: 1,
      resumed: false,
    );
  }
}

class MockClipPlayer extends Mock implements LocalAudioClipPlayer {}
