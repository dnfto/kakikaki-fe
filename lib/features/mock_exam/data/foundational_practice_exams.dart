import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

const foundationalPracticeExams = [
  MockExam(level: JLPTLevel.n5, round: 2, questions: [
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      prompt: '「きた」の反対はどれですか。',
      options: ['みなみ', 'ひがし', 'にし', 'うえ'],
      correctOption: 0,
      explanation: (
        ko: '방향에서 「北（きた）」의 반대는 「南（みなみ）」입니다.',
        en: 'The opposite of north (きた) is south (みなみ).',
        ja: '方角の「北（きた）」の反対は「南（みなみ）」です。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      passage: 'この店は午後七時に閉まります。',
      prompt: '「午後」の読み方を選んでください。',
      options: ['ごぜん', 'ごご', 'あと', 'ごはん'],
      correctOption: 1,
      explanation: (
        ko: '「午後」는 「ごご」로 읽습니다. 정오 이후를 뜻합니다.',
        en: '午後 is read ごご and means the time after noon.',
        ja: '「午後」は「ごご」と読み、昼の十二時より後を表します。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'わたしは毎朝七時（　）起きます。',
      options: ['と', 'を', 'に', 'も'],
      correctOption: 2,
      explanation: (
        ko: '기상 시각처럼 구체적인 시점을 나타낼 때 「七時に」처럼 조사 「に」를 씁니다.',
        en: 'Use に after a specific time to say when something happens.',
        ja: '動作が起こる時刻には「七時に」のように「に」を使います。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'ここは図書館です。大きな声で話さ（　）ください。',
      options: ['なくて', 'なかった', 'なければ', 'ないで'],
      correctOption: 3,
      explanation: (
        ko: '「〜ないでください」는 어떤 행동을 하지 말아 달라는 요청입니다.',
        en: 'Use 〜ないでください to ask someone not to do something.',
        ja: '「〜ないでください」は、しないように頼む表現です。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'Ａ「きのう学校へ行きましたか。」\nＢ「いいえ、（　）。」',
      options: ['行きませんでした', '行きました', '行きます', '行きましょう'],
      correctOption: 0,
      explanation: (
        ko: '「きのう」는 과거이고 「いいえ」 뒤에는 부정형 「行きませんでした」가 맞습니다.',
        en: 'Yesterday requires the past tense, and いいえ calls for the negative 行きませんでした.',
        ja: '「きのう」のことを「いいえ」と答えるので、過去の否定形を使います。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: 'きょうは日曜日です。朝、雨が降りました。昼には雨がやんだので、ミナさんは公園へ行きました。',
      prompt: 'ミナさんはいつ公園へ行きましたか。',
      options: ['土曜日の朝', '日曜日の昼', '日曜日の朝', '月曜日の昼'],
      correctOption: 1,
      explanation: (
        ko: '일요일 낮에 비가 그친 뒤 공원에 갔습니다.',
        en: 'Mina went to the park on Sunday around noon, after the rain stopped.',
        ja: '日曜日の昼、雨がやんでから公園へ行きました。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '母は赤いかばんを持っています。父のかばんは黒です。わたしのかばんは青です。',
      prompt: '青いかばんはだれのですか。',
      options: ['母', '父', 'わたし', '友だち'],
      correctOption: 2,
      explanation: (
        ko: '마지막 문장 「わたしのかばんは青です」에 답이 있습니다.',
        en: 'The final sentence says the speaker’s bag is blue.',
        ja: '最後の文に「わたしのかばんは青です」とあります。',
      ),
    ),
  ]),
  MockExam(level: JLPTLevel.n4, round: 2, questions: [
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      prompt: '明日の朝までに、借りた本を図書館に（　）ください。',
      options: ['入れて', '借りて', '返して', '開けて'],
      correctOption: 2,
      explanation: (
        ko: '빌린 것을 원래 주인에게 돌려주는 것은 「返す」입니다.',
        en: '返す means to return something to its owner, such as a library book.',
        ja: '借りた物を持ち主に戻すことを「返す」と言います。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      passage: '集合時間は十時です。遅れないでください。',
      prompt: '「集合」の読み方を選んでください。',
      options: ['しゅうごう', 'じゅうごう', 'しゅごう', 'しゅうご'],
      correctOption: 0,
      explanation: (
        ko: '「集合」는 「しゅうごう」로 읽으며, 정해진 곳에 모이는 일을 뜻합니다.',
        en: '集合 is read しゅうごう and means gathering at an agreed place.',
        ja: '「集合」は「しゅうごう」と読み、決めた場所に集まることです。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: '来週の旅行のホテルはまだ決めていません。今夜予約して（　）。',
      options: ['みえます', 'あります', 'きえます', 'おきます'],
      correctOption: 3,
      explanation: (
        ko: '「〜ておく」는 나중을 위해 미리 해 두는 행동을 나타냅니다.',
        en: '〜ておく describes doing something in advance for later.',
        ja: '「〜ておく」は後のためにあらかじめすることを表します。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: '授業が終わった（　）、駅で友だちに会いました。',
      options: ['前に', '後で', 'ながら', 'までに'],
      correctOption: 1,
      explanation: (
        ko: '동사의 과거형에 「後で」를 붙이면 일이 끝난 뒤의 행동을 나타냅니다.',
        en: 'A past-form verb followed by 後で shows what happened afterward.',
        ja: '動詞のた形に「後で」を続けると、その次にしたことを表せます。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: '窓の向こうに山が（　）。わたしは何もしなくても目に入ります。',
      options: ['見えます', '見ます', '見せます', '見つけます'],
      correctOption: 0,
      explanation: (
        ko: '「見える」는 의식적으로 보려고 하지 않아도 눈에 들어오는 것을 나타냅니다.',
        en: '見える means being visible without deliberately looking.',
        ja: '「見える」は、意識して見なくても目に入ることを表します。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '駅の前の郵便局は、平日は夕方五時まで開いています。土曜日は昼十二時まで開いています。日曜日は休みです。',
      prompt: '次のうち、郵便局が開いているのはいつですか。',
      options: ['月曜日の午後六時', '土曜日の午後二時', '日曜日の午前十時', '土曜日の午前十一時'],
      correctOption: 3,
      explanation: (
        ko: '토요일은 정오까지 영업하므로 토요일 오전 11시에 이용할 수 있습니다.',
        en: 'The post office is open until noon on Saturdays, so 11 a.m. Saturday works.',
        ja: '土曜日は昼十二時までなので、午前十一時には開いています。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '鈴木さん、お借りした青い傘を受付に置きました。黒い傘はわたしの物なので、そちらは取らないでください。田村',
      prompt: '鈴木さんは何をすればいいですか。',
      options: ['黒い傘を受付に置く', '受付で青い傘を受け取る', '田村さんに黒い傘を返す', '受付の傘を二本持って帰る'],
      correctOption: 1,
      explanation: (
        ko: '다무라 씨가 돌려준 파란 우산을 안내 데스크에서 받으면 됩니다.',
        en: 'Suzuki should collect the returned blue umbrella at the front desk.',
        ja: '田村さんが返した青い傘を受付で受け取ります。',
      ),
    ),
  ]),
];
