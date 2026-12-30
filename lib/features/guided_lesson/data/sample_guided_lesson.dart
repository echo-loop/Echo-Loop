import '../../../config/regional_service_endpoints.dart';
import '../domain/guided_lesson.dart';
import '../domain/guided_lesson_offer.dart';

/// 固定的一句 C1 讲解，供开发时直接打开引导，不必每次从测评开始。
///
/// [audioPath] 是已下载到本机的 [sampleLessonAudioUrl]，与正式流程一样播放本机文件。
GuidedLessonSession sampleGuidedLessonSession(String audioPath) =>
    GuidedLessonSession(
      candidate: LessonCandidate(
        questionId: 'sample',
        level: 'C1',
        audioPath: audioPath,
      ),
      lesson: GuidedLesson.fromJson(_sampleLesson),
      isPreview: true,
    );

final sampleLessonAudioUrl = Uri.parse(
  '$globalStaticCdnBaseUrl/assessment/en/'
  '0492ac5e-a233-4a14-9281-42d421aae50f.m4a',
);

const _sampleLesson = <String, Object>{
  'sentence': {
    'text': "I wrote to the Arts Council a week ago about getting a grant for my new book, and they still haven't replied.",
    'startMs': 40,
    'endMs': 5490,
  },
  'translation': '我一周前写信给艺术委员会，询问能否为我的新书申请一笔资助，但他们到现在还没有回复。',
  'senseGroups': [
    {
      'text': 'I wrote to the Arts Council',
      'startMs': 40,
      'endMs': 1360,
      'meaning': '我写信给艺术委员会',
      'note': '这里的 wrote to 表示“写信给某人或机构”，不只是“写了某些内容”。',
      'example': {
        'sentence': 'I wrote to the school about the trip.',
        'translation': '我写信给学校询问这次旅行的事。',
      },
    },
    {
      'text': 'a week ago',
      'startMs': 1320,
      'endMs': 1980,
      'meaning': '一周前',
      'note': 'ago 放在时间长度之后，表示“距今……以前”，通常与一般过去时连用。',
      'example': {
        'sentence': 'She called me two days ago.',
        'translation': '她两天前给我打了电话。',
      },
    },
    {
      'text': 'about getting a grant for my new book,',
      'startMs': 1900,
      'endMs': 3830,
      'meaning': '询问为我的新书申请资助的事',
      'note': 'about 后接动名词 getting；grant 在这里指资助或拨款。',
      'example': {
        'sentence': 'He asked about getting a grant for his project.',
        'translation': '他询问了为自己的项目申请资助的事。',
      },
    },
    {
      'text': "and they still haven't replied.",
      'startMs': 3800,
      'endMs': 5490,
      'meaning': '而他们到现在仍没有回复',
      'note': "still haven't + 过去分词强调“直到现在仍未发生”；这里的 they 指艺术委员会的人。",
      'example': {
        'sentence':
            "I sent the form yesterday, and they still haven't replied.",
        'translation': '我昨天寄出了表格，他们到现在还没有回复。',
      },
    },
  ],
  'fineSenseGroups': [
    {
      'text': 'I wrote',
      'startMs': 40,
      'endMs': 400,
      'meaning': '我写了信',
      'note': 'wrote 是 write 的过去式，说明写信这件事发生在过去。',
      'example': {
        'sentence': 'I wrote to my cousin last night.',
        'translation': '我昨晚给表亲写了信。',
      },
    },
    {
      'text': 'to the Arts Council',
      'startMs': 360,
      'endMs': 1360,
      'meaning': '给艺术委员会',
      'note': 'write to someone 是“给某人写信”；to 标明信件的接收对象。',
      'example': {
        'sentence': 'Mia wrote to the museum for information.',
        'translation': '米娅写信给博物馆询问信息。',
      },
    },
    {
      'text': 'a week ago',
      'startMs': 1320,
      'endMs': 1980,
      'meaning': '一周前',
      'note': 'ago 放在时间长度之后，表示“距今……以前”，通常与一般过去时连用。',
      'example': {
        'sentence': 'She called me two days ago.',
        'translation': '她两天前给我打了电话。',
      },
    },
    {
      'text': 'about getting a grant',
      'startMs': 1900,
      'endMs': 2980,
      'meaning': '询问申请资助的事',
      'note': 'about 后面用 getting 这样的动名词形式，表示谈论或询问某件事。',
      'example': {
        'sentence': 'We talked about getting a loan.',
        'translation': '我们谈了申请贷款的事。',
      },
    },
    {
      'text': 'for my new book,',
      'startMs': 2940,
      'endMs': 3830,
      'meaning': '用于我的新书',
      'note': 'for 在这里表示资助的用途或对象，即这笔资助是为了新书。',
      'example': {
        'sentence': 'She received funding for her film.',
        'translation': '她获得了拍摄电影的资金。',
      },
    },
    {
      'text': 'and they still',
      'startMs': 3800,
      'endMs': 4540,
      'meaning': '而他们仍然',
      'note': "still 放在主语 they 后、助动词 haven't 前，强调情况持续到现在。",
      'example': {
        'sentence': 'The shop is still open.',
        'translation': '那家店仍然开着。',
      },
    },
    {
      'text': "haven't replied.",
      'startMs': 4500,
      'endMs': 5490,
      'meaning': '还没有回复',
      'note': "现在完成时 haven't replied 表示截至现在还没回复；reply 在这里是不及物动词，不直接接宾语。",
      'example': {
        'sentence': "I emailed him, but he hasn't replied.",
        'translation': '我给他发了邮件，但他还没有回复。',
      },
    },
  ],
  'vocabulary': [
    {'term': 'write to', 'note': '给某人写信或发邮件联系。这里的 wrote to 表示“联系了……”，不一定是手写信。'},
    {
      'term': 'get a grant',
      'note': '获得一笔资助。grant 常指政府、机构等提供的专项资金，常与 get、apply for 搭配。',
    },
    {
      'term': 'reply',
      'note': '回复、答复。reply to someone 表示“回复某人”；这里指 Arts Council 还没有回复。',
    },
  ],
  'listening': [
    {
      'phrase': "they still haven't replied",
      'note': "haven't 中的 /v/ 常与后面的 /r/ 连读，haven't replied 听起来可能像一个紧凑的音组；注意 haven't 表示“还没有”。",
    },
  ],
  'grammar': [
    {
      'point': '并列句与现在完成时',
      'note': "and 连接两个情况：一周前写信联系，以及到现在仍未收到回复。haven't replied 用现在完成时，强调“截至现在还没有回复”；still 加强“仍然”的意思。",
    },
  ],
};
