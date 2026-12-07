import 'dart:collection';

/// 把不同实时 ASR 协议的已确认片段和可修订片段组装成同一份转录。
class RealtimeAsrTranscriptAccumulator {
  final StringBuffer _committedText = StringBuffer();
  final SplayTreeMap<int, String> _indexedSegments = SplayTreeMap();
  String _partialText = '';
  String _unindexedText = '';

  /// 追加已确认文本并替换当前可修订文本。
  void update({String committedText = '', String partialText = ''}) {
    _committedText.write(committedText);
    _partialText = partialText;
  }

  /// 按序号更新一个可重复到达的句子片段。
  void updateSegment({required int id, required String text}) {
    if (text.trim().isEmpty) return;
    _indexedSegments[id] = text;
  }

  /// 合并没有片段序号的旧版累计快照或后续文本。
  void mergeSnapshot(String text) {
    _unindexedText = _mergeTranscriptSnapshot(_unindexedText, text);
  }

  /// 当前完整转录，包含所有已确认片段和最新的可修订片段。
  String get transcript {
    if (_indexedSegments.isNotEmpty) return _indexedSegments.values.join();
    if (_unindexedText.isNotEmpty) return _unindexedText;
    return '$_committedText$_partialText';
  }
}

String _mergeTranscriptSnapshot(String previous, String next) {
  final before = previous.trimRight();
  final after = next.trim();
  if (before.isEmpty) return after;
  if (after.isEmpty || before == after || before.startsWith(after)) {
    return before;
  }
  if (after.startsWith(before)) return after;

  final maxOverlap = before.length < after.length
      ? before.length
      : after.length;
  for (var overlap = maxOverlap; overlap > 0; overlap--) {
    if (before.endsWith(after.substring(0, overlap))) {
      return '$before${after.substring(overlap)}';
    }
  }
  return '$before $after';
}
