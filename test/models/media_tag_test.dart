import 'package:echo_loop/features/community_collections/models/key_vocabulary.dart';
import 'package:echo_loop/models/media_tag.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const json = {
    'id': 'science',
    'translations': {
      'en': {'name': 'Science'},
      'zh-CN': {'name': '科学探索'},
    },
  };

  test('标签按界面语言显示名称，本地存储往返一致', () {
    final stored = MediaTag.encodeForStorage([MediaTag.fromJson(json)]);
    final tag = MediaTag.decodeFromStorage(stored).single;
    expect(tag.id, 'science');
    expect(tag.nameFor('zh'), '科学探索');
    expect(tag.nameFor('en'), 'Science');
    expect(tag.nameFor('ja'), 'Science');
  });

  test('没有标签时不写入，缺失或损坏的本地内容按没有标签处理', () {
    expect(MediaTag.encodeForStorage(const []), isNull);
    expect(MediaTag.listFromJson(null), isEmpty);
    expect(MediaTag.decodeFromStorage('{broken'), isEmpty);
  });

  test('服务端返回的标签缺少名称时报错', () {
    expect(
      () => MediaTag.listFromJson([
        {'id': 'science', 'translations': <String, Object?>{}},
      ]),
      throwsFormatException,
    );
  });

  test('关键词汇解析释义，缺少释义时仍保留词条', () {
    final items = KeyVocabulary.listFromJson([
      {
        'text': 'draw on something',
        'type': 'phrase',
        'translations': {
          'zh-CN': {'definition': '利用某种资源或经验'},
        },
      },
      {'text': 'intonation'},
    ]);
    expect(items.first.definitionFor('zh'), '利用某种资源或经验');
    expect(items.last.text, 'intonation');
    expect(items.last.definitionFor('zh'), isNull);
    expect(KeyVocabulary.listFromJson(null), isEmpty);
  });
}
