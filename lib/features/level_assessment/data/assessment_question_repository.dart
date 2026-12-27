import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import '../../../services/app_logger.dart';
import '../../../services/reliable_http_downloader.dart';
import '../domain/assessment_question.dart';
import 'assessment_question_api.dart';
import 'recent_question_store.dart';

const _logTag = 'LevelAssessment';

/// 题目及已下载到本机的音频。
typedef PreparedQuestion = ({AssessmentQuestion question, String audioPath});

/// 所有等级的题目都已用完。
class QuestionsExhaustedException implements Exception {
  const QuestionsExhaustedException();

  @override
  String toString() => '没有更多可用题目';
}

/// 为一次测评提供题目：去重、预先下载音频，结束后删除临时文件。
class AssessmentQuestionRepository {
  AssessmentQuestionRepository({
    required this._api,
    required this._recent,
    required this._downloader,
    required this._resolveTempDirectory,
    required this._locale,
    required this._isChinaUser,
    @visibleForTesting this._createSessionDirectory = _createDirectory,
  });

  /// 接口一次最多排除的题目数。
  static const _maxExcluded = 50;

  final AssessmentQuestionRemoteDataSource _api;
  final RecentQuestionStore _recent;
  final ReliableHttpDownloader _downloader;
  final Future<Directory> Function() _resolveTempDirectory;
  final String _locale;
  final bool _isChinaUser;
  final Future<Directory> Function(Directory temp) _createSessionDirectory;

  final _cancelToken = CancelToken();
  final _usedIds = {
    for (final level in QuestionLevel.values) level: <String>{},
  };
  final _prepared = <QuestionLevel, Future<PreparedQuestion?>>{};
  final _exhausted = <QuestionLevel>{};
  Future<Directory>? _directory;
  bool _isDisposed = false;

  /// 按顺序取第一个仍有题目的等级；网络或音频失败时抛出，可直接重试。
  Future<PreparedQuestion> take(List<QuestionLevel> levels) async {
    for (final level in levels) {
      if (_exhausted.contains(level)) continue;
      final next = await _takeLevel(level);
      if (next != null) {
        _usedIds[level]!.add(next.question.id);
        await _recent.add(next.question);
        return next;
      }
      _exhausted.add(level);
      AppLogger.log(_logTag, '等级 ${level.apiValue} 的题目已用完，改用其他等级');
    }
    throw const QuestionsExhaustedException();
  }

  Future<PreparedQuestion?> _takeLevel(QuestionLevel level) async {
    final prepared = _prepared.remove(level);
    if (prepared != null) {
      try {
        return await prepared;
      } on Object catch (error) {
        AppLogger.log(_logTag, '提前加载的题目不可用，重新获取: $error');
      }
    }
    return _prepare(level);
  }

  /// 提前准备可能用到的题目，失败时忽略，真正需要时会重新获取。
  void prefetch(Iterable<QuestionLevel> levels) {
    for (final level in levels.toSet()) {
      if (_isDisposed || _exhausted.contains(level)) continue;
      _prepared.putIfAbsent(level, () => _prepare(level)..ignore());
    }
  }

  Future<PreparedQuestion?> _prepare(QuestionLevel level) async {
    final used = _usedIds[level]!;
    final recent = _recent.read(level).where((id) => !used.contains(id));
    final excluded = {...used, ...recent.take(_maxExcluded - used.length)};
    var question = await _fetch(level, excluded);
    if (question == null && excluded.length > used.length) {
      // 没有更新的题目时允许重复以前测过的，但同一次测评内不重复。
      question = await _fetch(level, used);
    }
    if (question == null) return null;
    // 创建目录时会清理旧目录，已结束的测评不能再执行，以免删除新测评的音频。
    if (_isDisposed) throw StateError('测评已结束');
    return (question: question, audioPath: await _download(question));
  }

  Future<AssessmentQuestion?> _fetch(
    QuestionLevel level,
    Set<String> excludedIds,
  ) => _api.fetchNext(
    level: level,
    locale: _locale,
    excludedIds: Set.of(excludedIds),
  );

  Future<String> _download(AssessmentQuestion question) async {
    final directory = await (_directory ??= _resolveTempDirectory().then(
      _createSessionDirectory,
    ));
    final sources = [
      if (_isChinaUser) ?question.audioUrlChina,
      question.audioUrl,
      if (!_isChinaUser) ?question.audioUrlChina,
    ];
    for (final (index, uri) in sources.indexed) {
      final extension = p.extension(uri.path);
      final path = p.join(directory.path, '${question.id}-$index$extension');
      try {
        await _downloader.download(
          uri: uri,
          savePath: path,
          allowResume: false,
          cancelToken: _cancelToken,
        );
        return path;
      } on ReliableDownloadException catch (error) {
        AppLogger.log(
          _logTag,
          '题目音频下载失败 id=${question.id} 线路=${index + 1}/${sources.length}: '
          '$error',
        );
        if (_isDisposed || index == sources.length - 1) rethrow;
      }
    }
    throw StateError('题目没有音频地址');
  }

  /// 每次测评使用独立目录，并清理上次异常退出时留下的文件。
  static Future<Directory> _createDirectory(Directory temp) async {
    final root = Directory(p.join(temp.path, 'level_assessment'));
    await _delete(root);
    await root.create(recursive: true);
    return root.createTemp('session_');
  }

  Future<void> dispose() async {
    _isDisposed = true;
    _cancelToken.cancel();
    final directory = _directory;
    if (directory == null) return;
    try {
      await _delete(await directory);
    } on FileSystemException catch (error) {
      // 创建失败时没有需要清理的内容。
      AppLogger.log(_logTag, '临时目录不可用: $error');
    }
  }

  static Future<void> _delete(Directory directory) async {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException catch (error) {
      // 残留的临时文件会在下次测评时再次清理。
      AppLogger.log(_logTag, '清理测评音频失败: $error');
    }
  }
}
