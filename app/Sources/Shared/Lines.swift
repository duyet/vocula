/// Texts to read aloud. Knowing the words means every guided take has an exact transcript.
/// A language without lines here is taught by saying anything.
enum Lines {
    /// What one recording reads: 12 to 18 seconds, which is as much as a voice needs (docs/reference-length.md),
    /// so nobody has to stop and start again after each line.
    static func passages(_ language: String) -> [String] {
        if let told = told[language] { return told }
        let lines = all[language] ?? [], gap = ["zh", "ja"].contains(language) ? "" : " "
        return stride(from: 0, to: lines.count, by: 3).map { lines[$0..<min($0 + 3, lines.count)].joined(separator: gap) }
    }

    /// Earlier versions read one line at a time.
    static func has(_ text: String, in language: String) -> Bool {
        passages(language).contains(text) || all[language]?.contains(text) == true
    }

    private static let told = [
        "en": [
            "The quiet river carried every word back to us. We sat on the old wooden bridge, shared some warm bread, and watched seven small boats drift past the harbour. Nobody wanted to go home yet.",
            "Please call me when the train arrives at the station. I will bring an umbrella, two cups of black coffee, and the yellow jacket you forgot last week. It should be easy to find me!",
            "Why would anyone leave a warm kitchen on a night like this? The rain is knocking on the window, the soup is almost ready, and somebody has to check if there is enough cheese.",
            "In this video, we will build a small tool step by step. First we measure twice, and then we cut only once. Take a breath, check the numbers, and try it again. Thank you for watching!",
        ],
        "vi": [
            "Dòng sông lặng lẽ mang từng lời nói quay về. Chúng tôi ngồi trên cây cầu gỗ cũ, chia nhau ổ bánh mì nóng và nhìn bảy chiếc thuyền nhỏ trôi qua bến. Chưa ai muốn về nhà cả.",
            "Khi tàu đến ga thì nhớ gọi cho tôi nhé. Tôi sẽ mang theo một chiếc ô, hai ly cà phê đen và chiếc áo màu vàng bạn để quên tuần trước. Tìm tôi dễ lắm!",
            "Sao lại có người muốn ra ngoài vào một đêm như thế này? Mưa đang gõ vào cửa sổ, nồi canh sắp chín rồi, và phải có ai đó xem nhà còn đủ trứng không chứ.",
            "Trong video này, chúng ta sẽ làm một công cụ nhỏ theo từng bước. Đo hai lần rồi mới cắt một lần. Hít một hơi, kiểm tra lại số liệu rồi thử lần nữa. Cảm ơn bạn đã xem, hẹn gặp lại!",
        ],
    ]

    static var sentences: [String] { Array(surprise.values.joined()) + all.values.joined() }

    /// Something to compare models with. Never what a recording says: a model would only have to repeat it.
    static func sentence(in language: String, unlike said: [String]) -> String? {
        ((surprise[language] ?? []) + (all[language] ?? []))
            .filter { line in !said.contains { $0.contains(line) } }
            .randomElement()
    }

    static let test = [
        "en": "This is how I sound now. Does it feel like me?",
        "vi": "Đây là giọng của tôi lúc này. Nghe có giống tôi không?",
        "zh": "这就是我现在的声音。听起来像我吗？",
        "ja": "これが今の私の声です。私らしく聞こえますか。",
        "ko": "지금 제 목소리는 이렇습니다. 저처럼 들리나요?",
        "fr": "Voici ma voix aujourd'hui. Est-ce qu'elle me ressemble ?",
        "de": "So klinge ich im Moment. Hört sich das nach mir an?",
        "es": "Así suena mi voz ahora. ¿Se parece a mí?",
        "pt": "É assim que a minha voz soa agora. Parece comigo?",
        "it": "Ecco come suona la mia voce adesso. Mi somiglia?",
    ]

    /// Lines for "Surprise me".
    static let surprise = [
        "en": [
            "Happy birthday! You are officially one year wiser, and only a little older.",
            "In a world where the coffee has run out, one hero must go to the shop.",
            "Attention please: the cat has taken over the meeting. Resistance is useless.",
            "Good morning! This is your future self. Go drink a glass of water.",
            "Breaking news: a local sock has been found, and its partner is still missing.",
            "Six slippery snails slid slowly seaward on a Sunday.",
        ],
        "vi": [
            "Chúc mừng sinh nhật! Thêm một tuổi mới, thêm nhiều niềm vui nhé.",
            "Trong một thế giới đã hết cà phê, một người hùng phải ra tiệm.",
            "Xin thông báo: con mèo đã chiếm phòng họp. Mọi kháng cự đều vô ích.",
            "Chào buổi sáng! Tôi là bạn trong tương lai đây. Uống một ly nước đi nhé.",
            "Tin nóng: đã tìm thấy một chiếc tất, chiếc còn lại vẫn đang mất tích.",
            "Buổi trưa ăn bưởi chua, buổi chiều ăn chuối ngọt.",
        ],
    ]

    static let all = [
        "en": [
            "The quiet river carried every word back to us.",
            "Please call me when the train arrives at the station.",
            "Seven small boats drifted past the harbour this morning.",
            "Why would anyone leave a warm kitchen on a night like this?",
            "Fresh bread, black coffee, and a window full of rain.",
            "First we measure twice, and then we cut only once.",
            "That is the best news I have heard all week!",
            "She chose the yellow jacket because it was easy to find.",
            "In this video, we will build a small tool step by step.",
            "Thank you for watching, and I will see you in the next one.",
            "The museum opens at nine and closes just before sunset.",
            "Take a breath, check the numbers, and try it again.",
        ],
        "vi": [
            "Dòng sông lặng lẽ mang từng lời nói quay về.",
            "Khi tàu đến ga thì nhớ gọi cho tôi nhé.",
            "Sáng nay có bảy chiếc thuyền nhỏ trôi qua bến.",
            "Sao lại có người muốn ra ngoài vào một đêm như thế này?",
            "Bánh mì nóng, cà phê đen và mưa ngoài cửa sổ.",
            "Chúng ta đo hai lần rồi mới cắt một lần.",
            "Đó là tin vui nhất tôi được nghe trong tuần này!",
            "Chị ấy chọn chiếc áo màu vàng cho dễ tìm.",
            "Trong video này, chúng ta sẽ làm một công cụ nhỏ.",
            "Cảm ơn bạn đã xem, hẹn gặp lại ở video sau.",
            "Bảo tàng mở cửa lúc chín giờ và đóng trước hoàng hôn.",
            "Hít một hơi, kiểm tra lại số liệu rồi thử lần nữa.",
        ],
        "zh": [
            "安静的河水把每一句话都带了回来。",
            "火车到站的时候，请给我打个电话。",
            "今天早上有七条小船漂过了港口。",
            "这样的夜晚，谁会离开温暖的厨房呢？",
            "新鲜的面包，黑咖啡，还有满窗的雨。",
            "我们先量两遍，然后只切一次。",
            "这是我这星期听到的最好的消息！",
            "在这个视频里，我们一步一步做一个小工具。",
        ],
        "ja": [
            "静かな川がすべての言葉を運んできました。",
            "電車が駅に着いたら、電話してください。",
            "今朝、七そうの小さな舟が港を通り過ぎました。",
            "こんな夜に、どうして暖かい台所を出るのでしょう。",
            "焼きたてのパンと黒いコーヒー、そして窓いっぱいの雨。",
            "まず二回測ってから、一回だけ切ります。",
            "それは今週聞いた中で一番いい知らせです！",
            "この動画では、小さな道具を順番に作ります。",
        ],
        "ko": [
            "고요한 강이 모든 말을 우리에게 다시 실어 왔습니다.",
            "기차가 역에 도착하면 전화해 주세요.",
            "오늘 아침 작은 배 일곱 척이 항구를 지나갔습니다.",
            "이런 밤에 누가 따뜻한 부엌을 떠나겠어요?",
            "갓 구운 빵과 블랙커피, 그리고 창밖 가득한 비.",
            "먼저 두 번 재고, 그다음 한 번만 자릅니다.",
            "이번 주에 들은 소식 중에 가장 좋은 소식이에요!",
            "이 영상에서는 작은 도구를 차근차근 만들어 보겠습니다.",
        ],
        "fr": [
            "La rivière tranquille nous a rapporté chaque mot.",
            "Appelle-moi quand le train arrivera à la gare.",
            "Sept petits bateaux ont longé le port ce matin.",
            "Qui quitterait une cuisine chaude par une nuit pareille ?",
            "Du pain frais, un café noir et la pluie à la fenêtre.",
            "On mesure deux fois, puis on coupe une seule fois.",
            "C'est la meilleure nouvelle de toute la semaine !",
            "Dans cette vidéo, nous construisons un petit outil pas à pas.",
        ],
        "de": [
            "Der stille Fluss trug jedes Wort zu uns zurück.",
            "Ruf mich bitte an, wenn der Zug am Bahnhof ankommt.",
            "Sieben kleine Boote trieben heute Morgen am Hafen vorbei.",
            "Wer würde in so einer Nacht eine warme Küche verlassen?",
            "Frisches Brot, schwarzer Kaffee und ein Fenster voller Regen.",
            "Erst messen wir zweimal, dann schneiden wir nur einmal.",
            "Das ist die beste Nachricht der ganzen Woche!",
            "In diesem Video bauen wir Schritt für Schritt ein kleines Werkzeug.",
        ],
        "es": [
            "El río tranquilo nos devolvió cada palabra.",
            "Llámame cuando el tren llegue a la estación, por favor.",
            "Siete barcos pequeños pasaron junto al puerto esta mañana.",
            "¿Quién dejaría una cocina caliente en una noche así?",
            "Pan recién hecho, café solo y una ventana llena de lluvia.",
            "Primero medimos dos veces y después cortamos una sola vez.",
            "¡Es la mejor noticia que he oído en toda la semana!",
            "En este vídeo vamos a construir una herramienta paso a paso.",
        ],
        "pt": [
            "O rio tranquilo trouxe cada palavra de volta.",
            "Ligue para mim quando o trem chegar à estação.",
            "Sete barquinhos passaram pelo porto hoje de manhã.",
            "Quem sairia de uma cozinha quente numa noite como esta?",
            "Pão fresco, café preto e a chuva na janela.",
            "Primeiro medimos duas vezes e depois cortamos uma só.",
            "Essa é a melhor notícia que ouvi a semana inteira!",
            "Neste vídeo, vamos criar uma pequena ferramenta passo a passo.",
        ],
        "it": [
            "Il fiume tranquillo ci ha riportato ogni parola.",
            "Chiamami quando il treno arriva in stazione, per favore.",
            "Sette piccole barche sono passate davanti al porto stamattina.",
            "Chi lascerebbe una cucina calda in una notte così?",
            "Pane fresco, caffè nero e la pioggia alla finestra.",
            "Prima misuriamo due volte, poi tagliamo una volta sola.",
            "È la notizia più bella di tutta la settimana!",
            "In questo video costruiamo un piccolo strumento passo dopo passo.",
        ],
    ]
}
