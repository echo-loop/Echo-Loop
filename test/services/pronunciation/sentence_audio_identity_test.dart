import 'package:echo_loop/services/pronunciation/sentence_audio_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CDN 文件名与 speak-sentence 后端对象键一致', () {
    expect(
      speakSentenceFileName('The weather is lovely today.'),
      'e264a054c8e879137fcb420644b69938190ab71944d9929e513cbe549fd3812c.mp3',
    );
  });

  test('文本哈希只受规范化文本影响', () {
    expect(speakSentenceFileName(' Hello. '), speakSentenceFileName('Hello.'));
    expect(
      speakSentenceFileName('Hello.'),
      '2d8bd7d9bb5f85ba643f0110d50cb506a1fe439e769a22503193ea6046bb87f7.mp3',
    );
  });

  test('NFC 与分解形式使用后端一致的 CDN 键', () {
    const composed = 'Café.';
    const decomposed = 'Cafe\u0301.';

    expect(
      speakSentenceFileName('  $decomposed  '),
      '7d84df6634452499da807a641b387dbcb28193ef940a6fb297ac86c652d5ca75.mp3',
    );
    expect(speakSentenceFileName(decomposed), speakSentenceFileName(composed));
    expect(normalizeSpeakSentenceText(decomposed), composed);
  });

  test('matches the backend text-only cache key for the favorites title', () {
    expect(
      speakSentenceFileName('certain children are timid'),
      'ec64e9f0535eeb0beb8231f66f51ad5a82b7c34ee1b3c1855f914faf028c127b.mp3',
    );
  });
}
