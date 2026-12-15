import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/additional_practice_exams.dart';
import 'package:kakikaki/features/mock_exam/data/foundational_practice_exams.dart';
import 'package:kakikaki/features/mock_exam/data/n3_practice_exam.dart';
import 'package:kakikaki/features/mock_exam/data/open_jlpt_practice_questions.dart';
import 'package:kakikaki/features/mock_exam/data/open_jlpt_n3_round.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

/// Original questions and the curated OpenJLPT grammar samples.
const practiceExams = [
  MockExam(level: JLPTLevel.n5, questions: [
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      passage: '毎朝、パンを食べます。',
      prompt: '「毎朝」の読み方を選んでください。',
      options: ['まいばん', 'まいあさ', 'まいにち', 'まいしゅう'],
      correctOption: 1,
      explanation: (
        ko: '「毎朝」는 「まいあさ」로 읽고, 매일 아침이라는 뜻입니다.',
        en: '毎朝 is read まいあさ and means “every morning.”',
        ja: '「毎朝」は「まいあさ」と読み、毎日の朝を表します。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      prompt: '雨が降っています。外へ行く前に、（　）を持っていきます。',
      options: ['つくえ', 'えんぴつ', 'さら', 'かさ'],
      correctOption: 3,
      explanation: (
        ko: '비가 올 때 가지고 나가는 물건은 「かさ」(우산)입니다.',
        en: 'A かさ is an umbrella, which you take with you when it rains.',
        ja: '雨にぬれないように、外へ「かさ」を持っていきます。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'きのう、友だち（　）いっしょに映画を見ました。',
      options: ['と', 'を', 'で', 'が'],
      correctOption: 0,
      explanation: (
        ko: '함께 행동하는 사람 뒤에는 조사 「と」를 씁니다. 「友だちと」는 친구와 함께라는 뜻입니다.',
        en: 'Use と after the person you do something with. 友だちと means “with a friend.”',
        ja: 'いっしょに何かをするとき、相手を表す言葉の後に「と」をつけます。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'Ａ「もう昼ごはんを食べましたか。」\nＢ「はい、さっき（　）。」',
      options: ['食べます', '食べません', '食べました', '食べませんでした'],
      correctOption: 2,
      explanation: (
        ko: '「さっき」는 조금 전이라는 뜻입니다. 「はい」라고 답했으므로 긍정 과거형 「食べました」가 맞습니다.',
        en: 'さっき means “a little while ago.” After はい, the affirmative past form 食べました fits.',
        ja: '「さっき」は少し前を表します。「はい」と答えているので、過去の「食べました」が合います。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'この部屋は（　）ありません。',
      options: ['広い', '広かった', '広くて', '広く'],
      correctOption: 3,
      explanation: (
        ko: 'い형용사는 마지막 「い」를 「く」로 바꾸고 「ありません」을 붙여 정중하게 부정할 수 있습니다.',
        en: 'To form a polite negative, replace the final い of 広い with く, then add ありません.',
        ja: '「広い」の最後の「い」を「く」に変えて、「ありません」をつけます。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '図書室は月曜日から金曜日まで開いています。\n時間は午前９時から午後４時までです。土曜日と日曜日は休みです。',
      prompt: '金曜日、図書室は何時に閉まりますか。',
      options: ['午前９時', '午後４時', '午後５時', '午後９時'],
      correctOption: 1,
      explanation: (
        ko: '금요일은 여는 날이고, 「午後４時まで」는 오후 4시까지라는 뜻입니다.',
        en: 'The room is open on Fridays. 午後４時まで means it stays open until 4 p.m.',
        ja: '金曜日は開いている日です。「午後４時まで」なので、午後４時に閉まります。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '森さんはいつも自転車で駅へ行きます。でも、火曜日の朝は雨でした。その日はバスで駅へ行きました。',
      prompt: '森さんは火曜日に何で駅へ行きましたか。',
      options: ['自転車', 'タクシー', 'バス', '電車'],
      correctOption: 2,
      explanation: (
        ko: '평소에는 자전거를 타지만, 비가 온 화요일에는 「バスで駅へ行きました」라고 했습니다.',
        en: 'Mori usually cycles, but the passage says Mori went to the station by bus that Tuesday.',
        ja: 'いつもは自転車ですが、雨が降った火曜日はバスで行きました。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '田中さんへ\n明日の朝、９時に駅の前に来てください。そこで新しい地図を渡します。\n山本',
      prompt: '山本さんはどこで地図を渡しますか。',
      options: ['駅の前', '田中さんの家', '学校の中', '図書室の前'],
      correctOption: 0,
      explanation: (
        ko: '「そこで」는 바로 앞 문장의 「駅の前」, 즉 역 앞을 가리킵니다.',
        en: 'そこで means “there.” It refers to 駅の前, in front of the station.',
        ja: '「そこで」は、一つ前の文にある「駅の前」を指しています。',
      ),
    ),
    openJlptN5Question,
  ]),
  MockExam(level: JLPTLevel.n4, questions: [
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      passage: '週末のために、レストランを予約しました。',
      prompt: '「予約」の読み方を選んでください。',
      options: ['ようやく', 'よやく', 'よかく', 'やくよ'],
      correctOption: 1,
      explanation: (
        ko: '「予約」의 읽기는 「よやく」이고, 자리를 미리 잡는 예약이라는 뜻입니다.',
        en: '予約 is read よやく and means a booking or reservation.',
        ja: '「予約」は「よやく」と読み、前もって席などを取っておくことです。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.vocabulary,
      prompt: '急いだので、電車の発車時刻に（　）。',
      options: ['片づけました', '乗り換えました', '見つかりました', '間に合いました'],
      correctOption: 3,
      explanation: (
        ko: '「時刻に間に合う」는 늦지 않고 정해진 시각에 맞추다는 뜻입니다.',
        en: '時刻に間に合う means making it in time for a set time.',
        ja: '「時刻に間に合う」は、決まった時刻に遅れないことです。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: '前は泳げませんでしたが、練習して、今は５０メートル泳げる（　）なりました。',
      options: ['ことに', 'ように', 'ために', 'までに'],
      correctOption: 1,
      explanation: (
        ko: '가능형 뒤에 「ようになる」를 붙이면 전에는 못 했던 일을 할 수 있게 된 변화를 나타냅니다.',
        en: 'A potential verb followed by ようになる shows a change in ability.',
        ja: '可能形に「ようになる」を続けると、前はできなかったことができるようになったと表せます。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: '学生証がないと入れません。学生証を持って（　）なりません。',
      options: ['きても', 'くると', 'きたら', 'こなければ'],
      correctOption: 3,
      explanation: (
        ko: '「～なければなりません」은 반드시 해야 하는 일을 나타냅니다. 「来る」의 형태는 「来なければ」입니다.',
        en: '～なければなりません expresses an obligation. 来る becomes 来なければ in this pattern.',
        ja: '「～なければなりません」は必要なことを表します。「来る」は「来なければ」になります。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.grammar,
      prompt: 'いつも起こる結果を表してください。\nこのボタンを押す（　）、ライトがつきます。',
      options: ['と', 'まで', 'しか', 'でも'],
      correctOption: 0,
      explanation: (
        ko: '「～と」는 버튼을 누르면 불이 켜지는 것처럼 조건에 따라 자동으로 일어나는 결과를 나타냅니다.',
        en: 'Use ～と for a regular or automatic result, such as a light turning on when you press a button.',
        ja: 'ボタンを押した結果、自動的にライトがつくので、条件を表す「と」を使います。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage: '明日の料理教室は、午前１０時から午後２時に変更になりました。場所は前と同じ２階です。エプロンは教室で借りられます。',
      prompt: '何が変わりましたか。',
      options: ['教室の階', '教室の日にち', '始まる時間', '借りられる物'],
      correctOption: 2,
      explanation: (
        ko: '오전 10시에서 오후 2시로 바뀌었고, 장소는 전과 같으므로 수업 시작 시간이 바뀌었습니다.',
        en: 'The start moved from 10 a.m. to 2 p.m. The room is unchanged.',
        ja: '場所は同じですが、開始時刻が午前１０時から午後２時に変わりました。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage:
          '佐藤さんは金曜日までに本を返す予定でした。仕事が遅くなり、金曜日は図書館へ行けませんでした。土曜日に行く前に、まず図書館に電話して開いているか確かめました。',
      prompt: '佐藤さんは何のために電話しましたか。',
      options: ['本を借りるため', '土曜日に開いているか知るため', '本を買うため', '仕事の時間を変えるため'],
      correctOption: 1,
      explanation: (
        ko: '토요일에 가기 전에 「開いているか確かめました」라고 했으므로, 문을 여는지 확인하려고 전화했습니다.',
        en: 'The passage says Sato called before visiting on Saturday to check whether the library was open.',
        ja: '「開いているか確かめました」とあるので、土曜日に開いているか聞くためです。',
      ),
    ),
    MockExamQuestion(
      skill: MockExamSkill.reading,
      passage:
          '夏の写真コンテストに参加したい人は、８月２０日までに写真を１枚送ってください。去年の写真も送れます。ただし、人が写っている場合は、その人に確認してください。',
      prompt: '人が写っている写真を送りたい人は、何をしなければなりませんか。',
      options: ['今年の写真を撮り直す', '８月２０日を過ぎてから送る', '写真を２枚送る', '写っている人に確認する'],
      correctOption: 3,
      explanation: (
        ko: '안내문 끝의 「ただし」 뒤 조건에 따라 사진 속 인물에게 확인해야 합니다.',
        en: 'The condition after ただし says to check with the person shown in the photo.',
        ja: '最後の「ただし」以降に、写っている人への確認が必要だと書いてあります。',
      ),
    ),
    openJlptN4Question,
  ]),
  n3PracticeExam,
  openJlptN3Round,
  ...foundationalPracticeExams,
  ...additionalPracticeExams,
];
