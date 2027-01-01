import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:flutter_test/flutter_test.dart';

const subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';
const podcastKey = 'https://podcasts.apple.com/us/podcast/show/id123?i=456';

Map<String, Object?> noAudio() => {
  'audioSource': null,
  'remoteAudioId': null,
  'podcastKey': null,
  'episodeGuid': null,
  'startMs': null,
  'endMs': null,
};

void main() {
  group('favorite sentence data', () {
    test('round-trips a community sentence and keys it by memorySubjectId', () {
      final sample = FavoriteSentenceData(
        memorySubjectId: subject.toUpperCase(),
        audio: CommunityAudioIdentity(remoteAudio),
        startMs: 1000,
        endMs: 3000,
      );

      expect(sample.naturalKey, subject);
      final decoded = FavoriteSentenceData.decode(sample.toData());
      expect(decoded.memorySubjectId, subject);
      expect(decoded.audio, CommunityAudioIdentity(remoteAudio));
      expect(decoded.startMs, 1000);
      expect(decoded.endMs, 3000);
    });

    test('round-trips a podcast sentence with key and guid', () {
      final sample = FavoriteSentenceData(
        memorySubjectId: subject,
        audio: PodcastAudioIdentity(
          podcastKey: podcastKey,
          episodeGuid: 'episode-1',
        ),
        startMs: 0,
        endMs: 500,
      );
      final decoded = FavoriteSentenceData.decode(sample.toData());
      expect(
        decoded.audio,
        isA<PodcastAudioIdentity>().having(
          (audio) => audio.episodeGuid,
          'episodeGuid',
          'episode-1',
        ),
      );
    });

    test('refuses a sentence without a syncable audio source', () {
      expect(
        () => FavoriteSentenceData.decode({
          ...noAudio(),
          'memorySubjectId': subject,
          'startMs': 1,
          'endMs': 2,
        }),
        throwsFormatException,
      );
    });

    test('refuses an empty range', () {
      expect(
        () => FavoriteSentenceData(
          memorySubjectId: subject,
          audio: CommunityAudioIdentity(remoteAudio),
          startMs: 3000,
          endMs: 3000,
        ),
        throwsFormatException,
      );
    });
  });

  group('favorite word and sense group data', () {
    test('a word needs a syncable audio source', () {
      expect(
        () => FavoriteWordData.decode({'word': 'run', ...noAudio()}),
        throwsFormatException,
      );
    });

    test('a word round-trips with its audio and range', () {
      final data = FavoriteWordData(
        word: 'run',
        audio: CommunityAudioIdentity(remoteAudio),
        context: const FavoriteSourceContext(startMs: 1000, endMs: 2000),
      );
      final decoded = FavoriteWordData.decode(data.toData());
      expect(decoded.word, 'run');
      expect(decoded.context.startMs, 1000);
      expect(decoded.context.endMs, 2000);
    });

    test('keeps word case as the key', () {
      final data = FavoriteWordData(
        word: 'Apple',
        audio: CommunityAudioIdentity(remoteAudio),
        context: const FavoriteSourceContext(startMs: null, endMs: null),
      );
      expect(data.naturalKey, 'Apple');
    });

    test('a word range must be ordered', () {
      expect(
        () => FavoriteWordData(
          word: 'run',
          audio: CommunityAudioIdentity(remoteAudio),
          context: const FavoriteSourceContext(startMs: 2000, endMs: 1000),
        ),
        throwsFormatException,
      );
    });

    test('sense group requires an ordered group range', () {
      expect(
        () => FavoriteSenseGroupData(
          phraseText: 'look up',
          displayText: 'look up',
          audio: CommunityAudioIdentity(remoteAudio),
          context: const FavoriteSourceContext(startMs: null, endMs: null),
          groupStartMs: 2000,
          groupEndMs: 1000,
        ),
        throwsFormatException,
      );
    });

    test('labels longer than 256 characters are not syncable', () {
      expect(isFavoriteLabelSyncable('w' * 256), isTrue);
      expect(isFavoriteLabelSyncable('w' * 257), isFalse);
      expect(isFavoriteLabelSyncable(''), isFalse);
    });
  });

  group('audio identity', () {
    test('rejects mixed community and podcast fields', () {
      expect(
        () => FavoriteAudioIdentity.decode({
          'audioSource': 'community',
          'remoteAudioId': remoteAudio,
          'podcastKey': podcastKey,
          'episodeGuid': null,
        }),
        throwsFormatException,
      );
    });

    test('rejects an unknown source', () {
      expect(
        () => FavoriteAudioIdentity.decode({
          'audioSource': 'local',
          'remoteAudioId': null,
          'podcastKey': null,
          'episodeGuid': null,
        }),
        throwsFormatException,
      );
    });

    test('delete data carries only the key field', () {
      expect(favoriteDeleteData(favoriteWordEntityType, 'run'), {
        'word': 'run',
      });
      expect(favoriteDeleteData(favoriteSentenceEntityType, subject), {
        'memorySubjectId': subject,
      });
    });
  });

  group('网盘身份', () {
    const folderKey = 'baidu:123456:/英语/BBC';
    CloudDriveAudioIdentity identity({String? fileName = '第一课.mp3'}) =>
        CloudDriveAudioIdentity(
          folderKey: folderKey,
          fileId: '987654321.mp3',
          fileName: fileName,
        );

    test('收藏往返保留目录、文件与文件名', () {
      final sample = FavoriteWordData(
        word: 'run',
        audio: identity(),
        context: const FavoriteSourceContext(startMs: 1000, endMs: 2000),
      );
      expect(sample.toData(), containsPair('audioSource', 'cloud_drive'));
      final audio = FavoriteWordData.decode(sample.toData()).audio;
      expect(audio, identity());
      expect((audio as CloudDriveAudioIdentity).fileName, '第一课.mp3');
    });

    test('文件名不参与身份比较，过长时不上传', () {
      expect(identity(fileName: '改名.mp3'), identity());
      expect(identity(fileName: 'n' * 513).fileName, isNull);
    });

    test('拒绝无效或与其它来源混用的字段', () {
      final fields = identity().toFields();
      for (final overrides in <Map<String, Object?>>[
        {'cloudFolderKey': 'baidu:123456:BBC'},
        {'cloudFileId': '987654321'},
        {'cloudFileId': null},
        {'episodeGuid': 'guid-1'},
      ]) {
        expect(
          () => FavoriteAudioIdentity.decode({...fields, ...overrides}),
          throwsFormatException,
          reason: '$overrides',
        );
      }
      expect(
        () => FavoriteAudioIdentity.decode({
          ...PodcastAudioIdentity(
            podcastKey: podcastKey,
            episodeGuid: 'guid-1',
          ).toFields(),
          'cloudFolderKey': folderKey,
        }),
        throwsFormatException,
      );
    });
  });

  group('favorite sentence text', () {
    test('a community favorite carries its sentence text', () {
      final sample = FavoriteWordData(
        word: 'run',
        audio: CommunityAudioIdentity(remoteAudio),
        context: const FavoriteSourceContext(startMs: 1000, endMs: 3000),
        sentenceText: 'Run fast.',
      );

      expect(sample.toData()['sentenceText'], 'Run fast.');
      expect(
        FavoriteWordData.decode(sample.toData()).sentenceText,
        'Run fast.',
      );
    });

    for (final audio in [
      PodcastAudioIdentity(
        podcastKey: podcastKey,
        episodeGuid: 'episode-guid-1',
      ),
      CloudDriveAudioIdentity(
        folderKey: 'baidu:123456:/英语/BBC',
        fileId: '987654321.mp3',
      ),
    ]) {
      test('${audio.runtimeType} 的句子、单词与意群都携带文字', () {
        const context = FavoriteSourceContext(startMs: 1000, endMs: 3000);
        final sentence = FavoriteSentenceData(
          memorySubjectId: subject,
          audio: audio,
          startMs: 1000,
          endMs: 3000,
          sentenceText: 'Run fast.',
        );
        final word = FavoriteWordData(
          word: 'run',
          audio: audio,
          context: context,
          sentenceText: 'Run fast.',
        );
        final senseGroup = FavoriteSenseGroupData(
          phraseText: 'run fast',
          displayText: 'Run fast',
          audio: audio,
          context: context,
          groupStartMs: null,
          groupEndMs: null,
          sentenceText: 'Run fast.',
        );

        expect([
          FavoriteSentenceData.decode(sentence.toData()).sentenceText,
          FavoriteWordData.decode(word.toData()).sentenceText,
          FavoriteSenseGroupData.decode(senseGroup.toData()).sentenceText,
        ], everyElement('Run fast.'));
      });
    }

    test('a payload written before the text field decodes with no text', () {
      final decoded = FavoriteSentenceData.decode({
        'memorySubjectId': subject,
        'audioSource': 'community',
        'remoteAudioId': remoteAudio,
        'podcastKey': null,
        'episodeGuid': null,
        'startMs': 1000,
        'endMs': 3000,
      });

      expect(decoded.sentenceText, isNull);
    });
  });
}
