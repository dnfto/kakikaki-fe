// SPDX-License-Identifier: CC-BY-SA-4.0
// Adapted from the grammar points te-mo-ii and ta-bakari by OpenJLPT contributors.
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
