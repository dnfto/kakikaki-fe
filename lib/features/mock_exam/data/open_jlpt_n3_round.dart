// SPDX-License-Identifier: CC-BY-SA-4.0
// Original questions adapted from the OpenJLPT N3 grammar catalog.
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

const _source = (
  label: 'OpenJLPT contributors · CC BY-SA 4.0',
  url:
      'https://github.com/evanclan/OpenJLPT/blob/0d1d3410bec90bd4098a7c72de820543cb4f707c/data/json/grammar/n3.json',
);

const openJlptN3Round = MockExam(level: JLPTLevel.n3, round: 2, questions: [
  MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      prompt: '「結論」の読み方はどれですか。',
      options: ['けつろん', 'けっろん', 'けつりん', 'かつろん'],
      correctOption: 0,
      explanation: (
        ko: '結論은 けつろん으로 읽으며 결론이라는 뜻입니다.',
        en: '結論 is read けつろん and means conclusion.',
        ja: '結論は「けつろん」と読みます。'
      )),
  MockExamQuestion(
      skill: MockExamSkill.grammar,
      source: _source,
      prompt: '暖房が壊れていたんですね。だから部屋が寒い（　）。',
      options: ['ためだ', 'わけだ', 'つもりだ', 'ばかりだ'],
      correctOption: 1,
      explanation: (
        ko: '〜わけだ는 사실에서 자연스럽게 도출되는 결론을 나타냅니다.',
        en: 'わけだ expresses a natural conclusion from a known fact.',
        ja: 'わけだは事実から自然に導かれる結論を表します。'
      )),
  MockExamQuestion(
      skill: MockExamSkill.grammar,
      source: _source,
      prompt: '来週の発表（　）、先生に質問したいことがあります。',
      options: ['に限って', 'を通じて', 'について', 'に向かって'],
      correctOption: 2,
      explanation: (
        ko: '〜について는 어떤 주제에 관해 이야기할 때 사용합니다.',
        en: 'について introduces the topic under discussion.',
        ja: 'については話題や対象を示します。'
      )),
  MockExamQuestion(
      skill: MockExamSkill.grammar,
      source: _source,
      prompt: '練習すればする（　）、発音が自然になってきました。',
      options: ['まで', 'だけ', 'しか', 'ほど'],
      correctOption: 3,
      explanation: (
        ko: '〜ば〜ほど는 정도에 따른 비례 변화를 나타냅니다.',
        en: '〜ば〜ほど expresses a proportional change.',
        ja: '〜ば〜ほどは程度に応じた変化を表します。'
      )),
  MockExamQuestion(
      skill: MockExamSkill.reading,
      passage:
          '市民講座の申し込みは金曜日までです。ただし、定員に達した場合は、それより早く受付を終了します。受講料は申し込みの後で払ってください。',
      prompt: 'この案内の内容と合っているものはどれですか。',
      options: [
        '金曜日より前に受付が終わることもある。',
        '受講料は申し込みの前に払う。',
        '金曜日から申し込みが始まる。',
        '定員は決まっていない。'
      ],
      correctOption: 0,
      explanation: (
        ko: '정원에 도달하면 금요일 전에 접수가 끝날 수 있습니다.',
        en: 'Registration can close early if capacity is reached.',
        ja: '定員に達すると金曜日より早く受付が終了します。'
      )),
  MockExamQuestion(
      skill: MockExamSkill.reading,
      passage:
          '駅前の店では、雨の日に限り、買った商品を無料で自宅まで届けてもらえる。ただし、当日の配達は午後二時までに申し込んだ人が対象だ。',
      prompt: '雨の日の午後一時に商品を買った人はどうできますか。',
      options: ['翌日まで申し込めない。', '必ず自分で持ち帰る。', 'その日の無料配達を申し込める。', '配達料金を必ず払う。'],
      correctOption: 2,
      explanation: (
        ko: '비 오는 날 오후 2시 이전이므로 당일 무료 배달을 신청할 수 있습니다.',
        en: 'It is a rainy day and before the 2 p.m. deadline.',
        ja: '雨の日で午後二時前なので当日の無料配達を申し込めます。'
      )),
]);
