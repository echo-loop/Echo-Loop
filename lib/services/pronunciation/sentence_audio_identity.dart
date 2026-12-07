import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// 与后端 `parseSpeakSentenceInput` 使用相同的 NFC 后去首尾空白规则。
String normalizeSpeakSentenceText(String text) => unorm.nfc(text).trim();

/// 只对后端规范化后的文本做 SHA-256；语言区域由 CDN 目录单独区分。
String speakSentenceFileName(String text) {
  final normalized = normalizeSpeakSentenceText(text);
  final digest = sha256.convert(utf8.encode(normalized)).toString();
  return '$digest.mp3';
}
