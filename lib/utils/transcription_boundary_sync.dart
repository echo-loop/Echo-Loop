import '../models/word_timestamp.dart';
import 'srt_generator.dart';

/// 将句子级 cue 的边界同步到对应首尾词，保持两级字幕时间一致。
///
/// 句子索引无效时保留原词时间；有效 cue 只调整首词起点和末词终点。
List<WordTimestamp> synchronizeWordTimestampsToSentenceBounds(
  List<TranscriptSentence> sentences,
  List<WordTimestamp> words,
) {
  final synchronizedWords = List<WordTimestamp>.of(words);

  for (final sentence in sentences) {
    final startWordIndex = sentence.startWordIndex;
    final endWordIndex = sentence.endWordIndex;
    if (startWordIndex == null ||
        endWordIndex == null ||
        startWordIndex < 0 ||
        endWordIndex < startWordIndex ||
        endWordIndex >= synchronizedWords.length ||
        sentence.startTime > sentence.endTime) {
      continue;
    }

    synchronizedWords[startWordIndex] = synchronizedWords[startWordIndex]
        .copyWith(startTime: sentence.startTime);
    synchronizedWords[endWordIndex] = synchronizedWords[endWordIndex].copyWith(
      endTime: sentence.endTime,
    );
  }

  return synchronizedWords;
}
