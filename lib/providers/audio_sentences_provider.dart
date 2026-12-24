/// 共享内存字幕 store（按音频只读投影）
///
/// 把一段音频的完整句子列表 `List<Sentence>` 常驻内存，供任意页面按
/// `audioItemId + sentenceIndex` 取相邻句（做 AI 翻译的前后句上下文）。
///
/// 设计要点：
/// - **卸载时机 = 观察者生命周期（autoDispose）**：由 [SentenceExplanationView] 等在
///   build 中 `ref.watch(audioSentencesProvider(id))` 撑起生命周期，视图离屏即自动
///   释放；同 audioItemId 的多个观察者（如 player PageView 相邻页）共享唯一实例。
///   不用 keepAlive，内存不无限累积。
/// - **单一真相源**：唯一真相源是 DB 的 `transcript_srt` 列，本 store 仅其只读投影；
///   仅用于取不可变的 [Sentence.text]，不承载可变的收藏态（`isBookmarked` 真相源在别处）。
///   字幕变更处（`updateTranscriptSrt`）需 `ref.invalidate(audioSentencesProvider(id))`
///   令投影重解析，保证与真相源同步。
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../database/providers.dart';
import '../models/sentence.dart';
import '../services/pronunciation/local_audio_range_player.dart';
import '../services/subtitle_parser.dart';
import '../services/transcript_sentences_loader.dart';

part 'audio_sentences_provider.g.dart';

/// 某音频的完整句子列表（index 0..N-1 连续，`list[i-1]/list[i+1]` 即前后句）。
///
/// 无字幕返回空列表；读取或解析失败时以错误结束。
/// 只读数据库与遗留字幕文件，与播放态解耦。
@riverpod
Future<List<Sentence>> audioSentences(Ref ref, String audioItemId) async {
  if (audioItemId.isEmpty) return const [];
  final dao = ref.read(audioItemDaoProvider);
  final srt = await dao.getTranscriptSrt(audioItemId);
  if (srt != null && srt.isNotEmpty) {
    return SubtitleParser.parseSubtitleString(srt);
  }
  // 旧版本把字幕存成文件，由加载器读取并回填到数据库。
  final row = await dao.getById(audioItemId);
  if (row == null) return const [];
  return loadTranscriptSentences(dao, audioItemFromDatabaseRow(row));
}
