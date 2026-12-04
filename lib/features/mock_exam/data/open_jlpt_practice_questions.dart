// SPDX-License-Identifier: CC-BY-SA-4.0
// Adapted from OpenJLPT grammar points te-mo-ii, ta-bakari, uchi-ni,
// tabi-ni, and wake-ni-wa-ikanai by OpenJLPT contributors.
// Prompts, choices, and explanations were written for Kakikaki.
// https://creativecommons.org/licenses/by-sa/4.0/
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

const _sourceLabel = 'OpenJLPT contributors · CC BY-SA 4.0';
const _grammarSource = 'https://github.com/evanclan/OpenJLPT/blob/'
    '0d1d3410bec90bd4098a7c72de820543cb4f707c/data/json/grammar';

const openJlptN5Question = MockExamQuestion(
  skill: MockExamSkill.grammar,
  prompt: 'Ａ「ここで写真を撮って（　）ですか。」\nＢ「はい、どうぞ。」',
  options: ['もいい', 'はいけない', 'ほしい', 'みたい'],
  correctOption: 0,
  explanation: (
    ko: '「動詞のて形＋もいいですか」는 허락을 구할 때 씁니다. 여기서는 사진을 찍어도 되는지 묻습니다.',
    en: 'Use the verb’s te-form with もいいですか to ask permission. Here the speaker asks if they may take a photo.',
    ja: '「動詞のて形＋もいいですか」は許可を求める表現です。ここでは写真を撮る許可を求めています。',
  ),
  source: (label: _sourceLabel, url: '$_grammarSource/n5.json'),
);

const openJlptN4Question = MockExamQuestion(
  skill: MockExamSkill.grammar,
  prompt: '「このかばんを買ってから、まだあまり時間がたっていません。」と同じ意味の文はどれですか。',
  options: [
    'このかばんを去年買いました。',
    'これからこのかばんを買います。',
    'このかばんは、ついさっき買ったばかりです。',
    'このかばんを買うかどうか、まだ決めていません。',
  ],
  correctOption: 2,
  explanation: (
    ko: '「동사의 た형＋ばかり」는 어떤 행동이 일어난 지 얼마 되지 않았음을 나타냅니다.',
    en: 'A past-tense verb followed by ばかり means the action happened recently.',
    ja: '「動詞のた形＋ばかり」は、あることをしてからあまり時間がたっていないという意味です。',
  ),
  source: (label: _sourceLabel, url: '$_grammarSource/n4.json'),
);

const _n3Source = (label: _sourceLabel, url: '$_grammarSource/n3.json');

const openJlptN3Questions = [
  MockExamQuestion(
    skill: MockExamSkill.grammar,
    prompt: 'このスープは冷めない（　）飲んでください。',
    options: ['たびに', 'うちに', 'おかげで', 'とおりに'],
    correctOption: 1,
    explanation: (
      ko: '「冷めないうちに」는 식기 전에, 즉 아직 따뜻할 때라는 뜻입니다.',
      en: '冷めないうちに means “before it gets cold,” while the soup is still warm.',
      ja: '「冷めないうちに」は、まだ温かい間に、という意味です。',
    ),
    source: _n3Source,
  ),
  MockExamQuestion(
    skill: MockExamSkill.grammar,
    passage: 'この曲を聴くたびに、子どものころを思い出します。',
    prompt: '同じ意味の文はどれですか。',
    options: [
      '子どものころは、この曲を毎日聴いていました。',
      'この曲を聴くまで、子どものころを思い出せません。',
      '子どものころを思い出したので、この曲を聴きました。',
      'この曲を聴くと、いつも子どものころを思い出します。',
    ],
    correctOption: 3,
    explanation: (
      ko: '「〜たびに」는 어떤 일이 일어날 때마다 같은 일이 반복됨을 나타냅니다.',
      en: '〜たびに means “each time.” Every time the speaker hears the song, it brings back childhood memories.',
      ja: '「〜たびに」は「〜するごとに」という意味です。曲を聴くと、いつも子どものころを思い出します。',
    ),
    source: _n3Source,
  ),
  MockExamQuestion(
    skill: MockExamSkill.grammar,
    prompt: '今日の当番は私です。みんなを残して先に帰る（　）。',
    options: ['わけにはいきません', 'ところでした', 'ことになっています', 'に違いありません'],
    correctOption: 0,
    explanation: (
      ko: '「〜わけにはいかない」는 책임이나 사정 때문에 어떤 행동을 할 수 없음을 나타냅니다.',
      en: '〜わけにはいかない expresses that circumstances or a responsibility prevent an action.',
      ja: '「〜わけにはいかない」は、事情や責任があって、その行動ができないことを表します。',
    ),
    source: _n3Source,
  ),
];
