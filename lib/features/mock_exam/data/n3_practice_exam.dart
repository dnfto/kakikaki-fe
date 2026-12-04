import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/open_jlpt_practice_questions.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

const n3PracticeExam = MockExam(level: JLPTLevel.n3, questions: [
  MockExamQuestion(
    skill: MockExamSkill.vocabulary,
    prompt: '工事のため、この店は来週の月曜日まで休みます。店は営業を一時的に（　）します。',
    options: ['再開', '中止', '延長', '移転'],
    correctOption: 1,
    explanation: (
      ko: '「中止」는 진행하던 일을 멈추는 것입니다. 여기서는 공사 기간에 영업을 멈춥니다.',
      en: '中止 means stopping an activity. The shop temporarily stops operating during construction.',
      ja: '「中止」は行っていたことをやめることです。ここでは工事の間、営業を止めます。',
    ),
  ),
  MockExamQuestion(
    skill: MockExamSkill.vocabulary,
    prompt: '担当者は席を外しています。「席を外す」とはどういう意味ですか。',
    options: ['いすを片づける', '仕事を辞める', '少しの間、その場を離れる', '席の予約を取り消す'],
    correctOption: 2,
    explanation: (
      ko: '「席を外す」는 잠시 자리를 비운다는 관용 표현입니다.',
      en: '席を外す is an expression meaning to step away for a short time.',
      ja: '「席を外す」は、少しの間その場を離れるという意味です。',
    ),
  ),
  ...openJlptN3Questions,
  MockExamQuestion(
    skill: MockExamSkill.reading,
    passage:
        '販売サイトで買った商品の返品は、受け取りから７日以内に連絡してください。お客様の都合で返品する場合、送料はお客様の負担となります。到着時に商品が壊れていた場合は、当店が送料を負担します。',
    prompt: '届いたときに商品が壊れていた人は、どうすればよいですか。',
    options: [
      '何も連絡せずに送り返す',
      '７日以内に連絡し、自分で送料を払う',
      '８日目に連絡する',
      '７日以内に連絡し、店に送料を負担してもらう'
    ],
    correctOption: 3,
    explanation: (
      ko: '반품은 받은 날부터 7일 이내에 연락해야 하며, 배송 당시 파손된 상품의 운송비는 가게가 부담합니다.',
      en: 'The customer must contact the shop within seven days. The shop covers shipping when an item arrives damaged.',
      ja: '受け取りから７日以内の連絡が必要です。到着時に壊れていた場合、送料は店が負担します。',
    ),
  ),
  MockExamQuestion(
    skill: MockExamSkill.reading,
    passage:
        '朝の通勤電車はいつも混んでいます。先月から、私はいつもより１５分早く家を出ることにしました。すると電車には座れる日が増えました。ただ、朝に洗濯する時間がなくなったので、洗濯は夜にしています。',
    prompt: '筆者について本文と合っているものはどれですか。',
    options: [
      '今は夜に洗濯しています。',
      '今も同じ時刻に家を出ています。',
      '早く出るようになってから、電車に座れなくなりました。',
      '通勤電車を使わなくなりました。'
    ],
    correctOption: 0,
    explanation: (
      ko: '마지막 문장에서 아침에 세탁할 시간이 없어져 밤에 세탁한다고 말합니다.',
      en: 'The last sentence says there is no longer time for laundry in the morning, so the writer does it at night.',
      ja: '最後の文に、朝は時間がなくなったため、夜に洗濯していると書いてあります。',
    ),
  ),
  MockExamQuestion(
    skill: MockExamSkill.reading,
    passage:
        '受講のみなさまへ\n今週の講座では、前回の講座で配った資料を使います。資料を持っていない方は、講座の前日までにメールでお知らせください。当日は受付で資料を配りません。',
    prompt: '前回の資料を持っていない人は何をする必要がありますか。',
    options: ['当日、受付で資料を受け取る', '講座の前日までにメールする', '講座のあとで資料を借りる', '新しい資料を持参する'],
    correctOption: 1,
    explanation: (
      ko: '자료가 없는 수강생은 강좌 전날까지 이메일로 알려야 합니다. 당일 현장에서는 배포하지 않습니다.',
      en: 'Anyone without the material must email by the day before class. The front desk will not distribute it on the day.',
      ja: '資料がない人は、講座の前日までにメールで知らせる必要があります。',
    ),
  ),
]);
