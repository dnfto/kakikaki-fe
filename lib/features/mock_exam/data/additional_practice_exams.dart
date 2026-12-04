import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

/// Original practice material for N2, N1, and Korean CSAT Japanese I.
const additionalPracticeExams = [
  MockExam(
    level: JLPTLevel.n2,
    questions: [
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        passage: '利用者から寄せられた意見を踏まえて、案内板の配置を見直した。',
        prompt: '「踏まえて」に最も近い意味はどれですか。',
        options: ['初めて伝えて', '考慮に入れて', '取り消して', '繰り返し尋ねて'],
        correctOption: 1,
        explanation: (
          ko: '「〜を踏まえて」는 앞의 정보나 사정을 고려해 다음 행동을 한다는 뜻입니다.',
          en: '〜を踏まえて means taking something into account before deciding or acting.',
          ja: '「〜を踏まえて」は、前の情報や事情を考慮して次の行動を取ることを表します。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        prompt: '工事を再開できる時期について、今週中に（　）をつけたい。',
        options: ['拍車', '拍子', '気配', 'めど'],
        correctOption: 3,
        explanation: (
          ko: '「めどをつける」는 일이 이루어질 때나 방법에 대해 어느 정도 전망을 세운다는 뜻입니다.',
          en: 'めどをつける means getting a clear idea of when or how something can be done.',
          ja: '「めどをつける」は、いつ、どのように実現できるかについて見通しを立てることです。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: '集計方法を変えれば楽になると思っていた。新しい方法を導入した（　）、入力の手間が減るまでには時間がかかった。',
        options: ['ものの', 'に従って', 'ことだから', 'に際して'],
        correctOption: 0,
        explanation: (
          ko: '「〜ものの」는 앞의 사실을 인정하면서 예상과 다른 결과를 이어 줍니다.',
          en: '〜ものの concedes a fact and introduces something that runs counter to the expectation it creates.',
          ja: '「〜ものの」は、前の事実を認めながら、そこから予想されることとは異なる事実を続けます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: '新店舗の開店（　）、近隣の住民に営業時間と搬入口を知らせた。',
        options: ['を問わず', 'に先立って', 'に反して', 'を除いて'],
        correctOption: 1,
        explanation: (
          ko: '「〜に先立って」는 어떤 일이 시작되기 전에 준비로 다른 일을 한다는 표현입니다.',
          en: '〜に先立って means “prior to,” often for an action taken in preparation for an event.',
          ja: '「〜に先立って」は、行事などの前に準備として別のことをする場合に使います。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: '使用後は電源を切るだけ（　）、コンセントからプラグも抜いてください。',
        options: ['にすぎず', 'によらず', 'でなく', 'とは限らず'],
        correctOption: 2,
        explanation: (
          ko: '「〜だけでなく、〜も」는 앞 행동에 더해 뒷 행동도 해야 한다는 뜻입니다.',
          en: '〜だけでなく、〜も adds a second action to the first. Both switching off and unplugging are required.',
          ja: '「〜だけでなく、〜も」で動作を加えています。電源を切り、プラグも抜く必要があります。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '市の陶芸講座では、初めて参加する人は午前の回を予約してください。午後の回は、この講座で基本を学んだことのある人が対象です。午前の予約に空きがない場合、午後の枠を代わりに利用することはできませんが、翌月の午前の回に申し込めます。',
        prompt: '初めて参加したい人が今月の午前の回を予約できなかった場合、どうできますか。',
        options: [
          '当日、午後の回に直接行ける',
          '午後の回を先に予約できる',
          '今月の午前に予約なしで参加できる',
          '翌月の午前の回に申し込める'
        ],
        correctOption: 3,
        explanation: (
          ko: '오후 과정은 이 강좌에서 기초를 배운 사람만 들을 수 있습니다. 오전 자리가 없으면 다음 달 오전에 신청할 수 있습니다.',
          en: 'Afternoon sessions are for previous participants. A first-time participant can apply for next month’s morning session.',
          ja: '午後はこの講座で基本を学んだ人が対象です。初参加の人は翌月の午前の回に申し込めます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '以前は、読書会で全員が同じ本を選ぶと、話し合いが深まると思っていた。ところが、今回は同じテーマについて別々の本を持ち寄る方法を試した。参加者は自分が使う言葉を説明しなければならず、その過程で、同じテーマでも立場や問いの立て方が違うことが見えてきた。',
        prompt: '筆者は、別々の本を持ち寄る方法にどのような良さを感じましたか。',
        options: [
          '同じテーマへの見方の違いに気づける',
          '本を読み終える時間を短くできる',
          '使う言葉を説明せずに話せる',
          '参加者全員の意見を一致させやすい'
        ],
        correctOption: 0,
        explanation: (
          ko: '서로 쓰는 말을 설명하는 과정에서 같은 주제에 대한 입장과 질문 방식이 다르다는 점을 발견했습니다.',
          en: 'Explaining their own terms helped the participants see how perspectives and questions differed even on the same topic.',
          ja: '使う言葉を説明し合う中で、同じテーマでも立場や問いの立て方が違うと分かりました。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '商店街では、配達の受付を各店ばらばらに行う方式から、窓口を一つにまとめる方式に変えた。当初は、配達件数が大幅に増えると予想していた。しかし実際には件数はほぼ変わらず、客が複数の店を回って手続きをする必要がなくなったことが、最も評価された。',
        prompt: '変更後に客から最も評価された点は何ですか。',
        options: [
          '配達を頼む客の数が増えたこと',
          '各店で別々に配達の手続きをしなくてよくなったこと',
          '商品が届くまでの日数が短くなったこと',
          '店ごとに配達の方法を選べるようになったこと'
        ],
        correctOption: 1,
        explanation: (
          ko: '이용 건수는 거의 그대로였지만, 손님이 가게마다 따로 배송 신청을 하지 않아도 됐다는 점이 좋은 평가를 받았습니다.',
          en: 'Delivery numbers hardly changed. Customers valued being able to complete the procedure without visiting each store separately.',
          ja: '件数はほぼ変わりませんでした。客は何軒も回って手続きをする必要がなくなった点を評価しました。',
        ),
      ),
    ],
  ),
  MockExam(
    level: JLPTLevel.n1,
    questions: [
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        passage: '彼女は指摘の内容を一つずつ確かめ、反論を差し挟むことなく最後まで聞いた。',
        prompt: '「反論を差し挟む」とはどういう意味ですか。',
        options: [
          '反論を後で文書にまとめる',
          '指摘の内容を言い換える',
          '話の途中に自分の反論を入れる',
          '相手に反論する機会を与える'
        ],
        correctOption: 2,
        explanation: (
          ko: '「差し挟む」는 진행 중인 말이나 행동의 중간에 다른 말이나 행동을 끼워 넣는다는 뜻입니다.',
          en: '差し挟む means inserting something into an ongoing exchange. Here it means interjecting with a counterargument.',
          ja: '「差し挟む」は進行中の話などの途中に何かを入れることです。ここでは途中で反論することを指します。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        prompt: '指示の前提を確認せず、曖昧な点を放置したまま作業を進めた。担当者の（　）な対応がやり直しを招いた。',
        options: ['杜撰', '丹念', '円滑', '周到'],
        correctOption: 0,
        explanation: (
          ko: '「杜撰（ずさん）」은 일의 처리나 내용에 빈틈이 많고 엉성함을 나타냅니다.',
          en: '杜撰（ずさん） describes work that is careless or poorly put together.',
          ja: '「杜撰」は仕事のやり方がいい加減で、誤りや抜けが多いことです。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: '担当者が隠していた事実が公になった。その事実は、報告書を読んだ人に調査の進め方への疑問を抱かせず（　）。',
        options: ['ともよい', 'には当たらない', 'じまいだった', 'にはおかない'],
        correctOption: 3,
        explanation: (
          ko: '「〜ずにはおかない」는 반드시 그런 결과를 일으킨다는 뜻입니다. 밝혀진 사실이 독자에게 조사 방식에 대한 의문을 품게 한다는 말입니다.',
          en: '〜ずにはおかない expresses a result that is bound to happen. The disclosure is sure to make readers question how the investigation was conducted.',
          ja: '「〜ずにはおかない」は、必ずそういう結果を引き起こすという意味です。公になった事実が、読者に疑問を抱かせるということです。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: 'まだ経験が浅い（　）、根拠を示さずに判断してよいわけではない。',
        options: ['にとどまらず', 'とはいえ', 'ならでは', 'に足る'],
        correctOption: 1,
        explanation: (
          ko: '「〜とはいえ」는 앞의 사실을 인정하되 뒤에서 그 사실에 관한 판단을 제한하는 표현입니다.',
          en: '〜とはいえ concedes a point before qualifying it. Inexperience does not justify making judgments without reasons.',
          ja: '「〜とはいえ」は前の事情を認めつつ、後でその事情についての判断を限定する表現です。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: '研究成果を公表する（　）、結論に至るまでのデータと手順も明らかにすべきだ。',
        options: ['にあたっては', 'をよそに', 'にひきかえ', 'はもとより'],
        correctOption: 0,
        explanation: (
          ko: '「〜にあたっては」는 중요한 일을 하는 시점이나 상황에서 지켜야 할 원칙을 밝힐 때 씁니다.',
          en: '〜にあたっては introduces what should be done on the occasion of an important action, here the publication of results.',
          ja: '「〜にあたっては」は、重要な行為をする際に必要なことや注意点を述べるときに使います。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '古い建物を保存すると言うと、現状のまま固定して暮らしから切り離すことだと思われがちだ。しかし、ある町では、使いにくかった段差を改修し、古い倉庫を市場として使い始めた。往時の姿は一部失われたが、取り壊しを当然視していた住民が、今では修理の方法を自ら議論している。',
        prompt: 'この事例を通じて筆者が示そうとしていることは何ですか。',
        options: [
          '外観が変わる改修は、どのような場合も保存にはならない',
          '建物を保存する目的は、住民の利用を減らすことにある',
          '古い建物の保存には、修理を専門家だけに任せる方法が最も有効だ',
          '現在の暮らしに沿った利用が、住民の保存への関心につながることがある'
        ],
        correctOption: 3,
        explanation: (
          ko: '창고를 오늘날에 맞게 개조해 시장으로 쓰게 된 뒤, 철거를 당연하게 여기던 주민들이 보전 방법에 관심을 갖게 됐습니다.',
          en: 'Adapting the warehouse for present-day use encouraged residents who once took demolition for granted to get involved in preserving it.',
          ja: '今の暮らしに合う市場に活用したことで、取り壊しを当然と見ていた住民が修理の仕方を考えるようになりました。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '検索結果の上位に並ぶ文章は、問いへの答えを見つける近道にはなる。だが、上位に並ぶ理由が、答えの確かさと常に一致するわけではない。たとえば、多く引用された説明が、後の研究によって修正されていることもある。手早く探す技能と、見つかった説明がいつ、何を根拠に書かれたかを調べる技能は、同一ではない。',
        prompt: '筆者の考えに最も近いものはどれですか。',
        options: [
          '研究に引用された説明は、その後も正しさが保証される',
          '検索の速さに加え、得た説明の根拠や時点を確かめる力が必要だ',
          '上位の説明は役に立たないため、検索結果の下位だけを見るべきだ',
          '検索順位と情報の確かさは、研究で扱う場合に限り一致する'
        ],
        correctOption: 1,
        explanation: (
          ko: '빠르게 검색하는 능력과 검색된 설명의 시점 및 근거를 검토하는 능력은 다르므로 둘 다 필요하다는 주장입니다.',
          en: 'Efficient searching helps, but it must be paired with the separate skill of checking when an explanation was written and what supports it.',
          ja: '手早く見つける力だけでなく、説明が書かれた時点と根拠を見極める力も必要だと述べています。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '試作品を使った人に意見を聞くと、不満ばかりが並ぶことがある。だが、複数の人が同じ箇所で言いよどんでいたなら、その事実は、言葉にされた苦情とは別の手がかりになる。意見を整理するとき、発言だけを数えれば比較は容易になるが、発言に至らなかったためらいが見えなくなる。',
        prompt: '筆者は利用者の意見を整理する際、何を重視していますか。',
        options: [
          '不満を集めず、発言した人数だけを比べること',
          '発言がない箇所は問題がなかったと判断すること',
          '発言内容とともに、複数の人がためらった場面にも注目すること',
          '比較のために、ためらいが見られた場面を記録から外すこと'
        ],
        correctOption: 2,
        explanation: (
          ko: '발언의 빈도만 세면 말로 표현되지 않은 망설임을 놓칩니다. 그 망설임도 문제를 찾는 단서가 됩니다.',
          en: 'Counting spoken comments alone misses hesitation that never became a complaint. Repeated hesitation can itself reveal a problem.',
          ja: '発言だけを数えると、言葉にならなかったためらいを取りこぼします。そのためらいも問題を見つける手がかりになります。',
        ),
      ),
    ],
  ),
  MockExam(
    // The app presents this as a separate exam category outside the JLPT levels.
    level: JLPTLevel.etc,
    questions: [
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        passage: 'あしたは　あさ　七時に　おきます。',
        prompt: '「七時」の　よみかたを　えらんでください。',
        options: ['しちじ', 'ななつ', 'しちにち', 'なのか', 'くじ'],
        correctOption: 0,
        explanation: (
          ko: '시각을 나타내는 「七時」는 일반적으로 「しちじ」로 읽습니다.',
          en: '七時 is normally read しちじ when referring to the time, seven o’clock.',
          ja: '時刻を表す「七時」はふつう「しちじ」と読みます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        passage: '旅館の　うけつけ\n客「すみません。ここで　にもつを　あずけることが　できますか。」',
        prompt: 'この客は　何を　したいですか。',
        options: [
          'にもつを　買いたい',
          'へやを　かえたい',
          'にもつを　しばらく　おいて　おきたい',
          'にもつを　駅へ　送りたい',
          'へやの　かぎを　なくしたと　いいたい'
        ],
        correctOption: 2,
        explanation: (
          ko: '「荷物を預ける」는 짐을 다른 사람이나 시설에 잠시 맡기는 표현입니다.',
          en: '荷物を預ける means leaving luggage in someone else’s care for a while.',
          ja: '「荷物を預ける」は、しばらくほかの人や施設に荷物を置いてもらうことです。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.vocabulary,
        prompt: '日本の家で　朝ごはんを　たべることに　なりました。食べる前に　よくいう　ことばは　どれですか。',
        options: ['ごちそうさまでした', 'いってらっしゃい', 'ただいま', 'おやすみなさい', 'いただきます'],
        correctOption: 4,
        explanation: (
          ko: '일본어에서 식사하기 전에는 「いただきます」, 식사가 끝난 뒤에는 「ごちそうさまでした」라고 말합니다.',
          en: 'いただきます is said before a meal. ごちそうさまでした is said afterwards.',
          ja: '食事の前には「いただきます」、食事の後には「ごちそうさまでした」と言います。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        prompt: 'きのう、駅（　）友だちに　会いました。',
        options: ['へ', 'で', 'の', 'を', 'と'],
        correctOption: 1,
        explanation: (
          ko: '어떤 행동이 일어난 장소 뒤에는 조사 「で」를 씁니다.',
          en: 'Use で after the place where an action happened. The meeting took place at the station.',
          ja: '行動をした場所には助詞の「で」を使います。友だちに会った場所は駅です。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.grammar,
        passage: 'Ａ「この　かばんは　どうですか。」\nＢ「すてきですが、もう少し　軽い　かばんを　見たいです。」',
        prompt: 'Ｂが　つぎに　いう　ことばとして　いちばん　いいものは　どれですか。',
        options: [
          'もっと　重い　かばんを　見せてください。',
          'この　かばんは　買ったことが　ありません。',
          '軽い　かばんは　買わないでください。',
          'ほかに　軽い　かばんは　ありますか。',
          'この　かばんを　ずっと　使っています。'
        ],
        correctOption: 3,
        explanation: (
          ko: 'B는 지금보다 조금 더 가벼운 가방을 보고 싶습니다. 다른 가벼운 가방이 있는지 묻는 말이 이어집니다.',
          en: 'B wants to see a lighter bag, so asking whether there are any other lightweight bags fits the conversation.',
          ja: 'Ｂは今見ているものより軽いかばんを見たいので、ほかに軽いかばんがあるか尋ねます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '公園を　きれいに　する　日\n日時：土曜日　午前九時から\n集合：公園の　南の　入り口\n手ぶくろは　会場で　わたします。飲みものは　じぶんで　もってきてください。雨のときは　日曜日の　同じ　時間に　おこないます。',
        prompt: '案内を　読んで、正しいものを　えらんでください。',
        options: [
          '北の　入り口に　あつまります。',
          '雨が　ふったら　活動は　なくなります。',
          '飲みものを　じぶんで　用意します。',
          '土曜日は　午後九時に　はじまります。',
          '手ぶくろを　じぶんで　買ってきます。'
        ],
        correctOption: 2,
        explanation: (
          ko: '음료는 각자 가져오라고 되어 있습니다. 장갑은 현장에서 나눠 줍니다.',
          en: 'Participants must bring their own drinks. Gloves will be handed out at the venue.',
          ja: '飲みものは各自で持ってきます。手ぶくろは会場で配られます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '木村さんへ\n明日の　昼に　電話する　つもりでしたが、仕事が　入ったので、その　時間は　むずかしく　なりました。夕方の　六時から　七時までなら　電話できます。この間で　何時が　いいか、メールで　知らせてください。\n吉田',
        prompt: '吉田さんが　電話できる　時間は　どれですか。',
        options: ['明日の　午後六時半', '明日の　正午', '明日の　午前七時', '今日の　午後六時半', '明日の　午後八時'],
        correctOption: 0,
        explanation: (
          ko: '내일 낮에는 일이 생겨 통화하기 어렵고, 같은 날 저녁 6시부터 7시 사이에는 통화할 수 있습니다.',
          en: 'Work made tomorrow at noon unavailable. Yoshida can call between 6 and 7 p.m. tomorrow.',
          ja: '明日の昼は仕事で電話できませんが、明日の午後六時から七時までは電話できます。',
        ),
      ),
      MockExamQuestion(
        skill: MockExamSkill.reading,
        passage:
            '駅前の店では、買ったものを家へ送るサービスがあります。午前十一時までに　たのむと、その日の夕方にとどきます。十一時より後に　たのむと、つぎの日にとどきます。店に来て、じぶんで持って帰ることもできます。',
        prompt: '午後一時に　送るように　たのんだら、買ったものは　いつ　とどきますか。',
        options: ['その日の　午前中', 'その日の　夕方', 'その日の　午後一時', '二日後', 'つぎの日'],
        correctOption: 4,
        explanation: (
          ko: '오후 1시는 오전 11시 이후이므로 안내에 따라 다음 날 도착합니다.',
          en: '1 p.m. is after the 11 a.m. cutoff, so the items arrive the next day.',
          ja: '午後一時は午前十一時より後です。そのため、つぎの日に届きます。',
        ),
      ),
    ],
  ),
];
