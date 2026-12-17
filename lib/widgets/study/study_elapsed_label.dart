import 'dart:async';

import 'package:flutter/material.dart';

/// 格式化本次学习时长：不足 1 小时显示 `mm:ss`，否则显示 `h:mm:ss`。
String formatStudyElapsed(Duration duration) {
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  final hours = duration.inHours;
  if (hours > 0) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }
  return '${duration.inMinutes.toString().padLeft(2, '0')}:$seconds';
}

/// 学习页底部的本次学习时长。
///
/// 直接读取页面学习计时器的累计值，与落库的学习时长同源；计时器因空闲、
/// 后台或完成弹窗暂停时数字随之停住。只在自身范围内每秒刷新，不重建页面。
class StudyElapsedLabel extends StatefulWidget {
  const StudyElapsedLabel({required this.elapsed, this.style, super.key});

  final Duration Function() elapsed;
  final TextStyle? style;

  @override
  State<StudyElapsedLabel> createState() => _StudyElapsedLabelState();
}

class _StudyElapsedLabelState extends State<StudyElapsedLabel> {
  Timer? _ticker;
  late String _text;

  @override
  void initState() {
    super.initState();
    _text = formatStudyElapsed(widget.elapsed());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = formatStudyElapsed(widget.elapsed());
      // 计时暂停时文本不变，不触发重绘。
      if (mounted && next != _text) setState(() => _text = next);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.schedule_outlined,
          size: (style?.fontSize ?? 12) + 1,
          color: style?.color,
        ),
        const SizedBox(width: 4),
        Text(
          _text,
          style: style?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
