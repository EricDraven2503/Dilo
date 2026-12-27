import Foundation

/// The line actually shown to the learner determines what would be useful to
/// say next. This is independent of the examiner and the number of turns.
enum QuestionCue: String, CaseIterable, Sendable {
    case name, origin, place, time, count, price, size, frequency, choice, preference
    case reason, example, feeling, compare, proposal, clarify, next, confirm, ask, person, activity, detail
    case subject, grade, school, duration, age, opinion, description

    // Prioritise what is being asked over the nouns mentioned in the question.
    // For example, "Why did you choose the small one?" asks for a reason.
    private static let rules: [(QuestionCue, NSRegularExpression)] = {
        let patterns: [(QuestionCue, String)] = [
            (.ask, #"\b(?:any questions|what (?:would|do) you (?:like|want) to (?:ask|know)|ask me|questions for me|что .{0,20}(?:спросить|узнать)|вопросы ко мне)\b|想问|想知道|想問|聞きたい|質問は"#),
            (.reason, #"\b(?:why|what makes|what made|what led|what caused|what (?:might|could|would) change your mind|reason|почему|зачем|причин\w*)\b|怎么会|为什么|為什麼|點解|咩原因|なぜ|どうして|理由|何でそう"#),
            (.proposal, #"\b(?:do you want me to|would you like me to|shall i|can i (?:offer|give|show)|хотите,? (?:я|чтобы))\b|要我帮|要我幫|我幫你.+好唔好|しましょうか"#),
            (.example, #"\b(?:an? (?:concrete |specific |personal )?example|for instance|(?:remember|describe|think of|tell me about) a time|what.{0,55}you(?:'ve|’ve| have) (?:ever )?(?:done|seen|experienced|tried)|пример\w*)\b|举个例|举例|例子|舉例|例を|例えば|具体例"#),
            (.compare, #"\b(?:compare|differences?|differ|pros and cons|trade.off|advantages? and disadvantages?|сравн\w*|разниц\w*|отлич\w*)\b|相比|区别|差别|比較|分別|唔同|違い|比べ|比べる"#),
            (.clarify, #"\b(?:what (?:exactly )?do you mean|what did you mean|clarify|rephrase|what does .+ mean|что .+ име\w* в виду|уточн\w*)\b|什么意思|咩意思|係咩意思|どういう意味|どういうこと"#),
            (.frequency, #"\b(?:how often|how many times|как часто|сколько раз)\b|多久一次|多长时间一次|幾耐一次|何回|どのくらいの頻度"#),
            (.opinion, #"\b(?:what (?:do|did|would) you think|your (?:view|opinion|take)|how do you see|matters? most to you|как (?:ты думаешь|вы думаете)|что .{0,10}дума\w*|ваше мнение|для вас важнее всего)\b|你怎么看|你觉得.+怎么样|最重要|你點睇|有咩睇法|どう思|お考え|一番重視"#),
            (.description, #"\b(?:describe|what (?:is|are|was|were) .{0,38} like|what does .{0,32} look like|опиш\w*|выглядит|расскажи\w* о)\b|描述|什么样|咩樣|形容|どんな感じ|説明して"#),
            (.choice, #"\b(?:or|either|which one|which of|или|либо)\b|还是|還是|定係|邊個好|どっち|それとも|どちら(?:が|に)"#),
            (.person, #"\b(?:who|whom|кто|кого|кем)\b|谁|邊個人|同邊個|誰|だれ"#),
            (.subject, #"\b(?:(?:what|which).{0,28}subject.{0,18}(?:like|enjoy|prefer)|favo[u]?rite (?:school )?subject|любимый предмет|предмет.{0,20}нравится)\b|喜欢.{0,6}课|鍾意.{0,6}科|好きな(?:科目|教科)"#),
            (.grade, #"\b(?:(?:what|which) (?:grade|class|year) are you in|в каком (?:ты |вы )?классе)\b|几年级|哪个班|幾年級|邊班|何年生|何組"#),
            (.school, #"\b(?:(?:what|which) school do you|where do you go to school|какая у тебя школа|в какой школе)\b|哪所学校|哪个学校|邊間學校|どの学校"#),
            (.age, #"\b(?:how old|what(?:'s| is) your age|сколько .{0,25}\bлет|возраст\w*)\b|几岁|幾歲|何歳|おいくつ"#),
            (.duration, #"\b(?:how long|how (?:much time|many (?:days|hours|minutes|weeks|years))|как долго|сколько времени)\b|多久|多长时间|幾耐|何時間|どのくらいの時間"#),
            (.price, #"\b(?:how much .{0,45}(?:cost|pay|charge|spend)|how much (?:is|are)|price|budget|сколько стоит|цена|бюджет\w*)\b|多少钱|多少錢|几块钱|幾多錢|價錢|いくら|予算"#),
            (.size, #"\b(?:what size|which size|how big|how large|размер\w*)\b|什么尺寸|多大杯|咩碼|咩size|サイズ|大きさ"#),
            (.time, #"\b(?:when|what time|which time|what day|which day|what date|how soon|how long|what hour|когда|во сколько|какое время|как долго|сколько времени)\b|什么时候|几点|哪天|多久|多长时间|幾點|幾時|邊日|幾耐|いつ|何時|何日|何曜日|どれくらい"#),
            (.count, #"\b(?:how many|how much|how old|what number|phone number|сколько|номер\w*|возраст\w*)\b|多大|多少|几[个张岁位人]|幾多|幾[個張歲位人]|いくつ|何[枚個人歳本台]|番号"#),
            (.origin, #"\b(?:where (?:are|do) you (?:come )?from|what country|which country|откуда|(?:из|в) какой стран[ые])\b|哪里人|来自哪|哪个国家|邊個國家|邊度人|由邊度嚟|出身|どこから来|どの国"#),
            (.place, #"\b(?:where|what city|which city|which station|which platform|which place|где|куда|город\w*)\b|哪里|哪儿|哪座城市|哪个城市|邊度|邊個站|どこ|どの駅"#),
            (.feeling, #"\b(?:how (?:do|did|are|would|does).{0,30}feel|how are you|how's it going|how (?:was|is) your day|как дела|как .{0,22}чувству\w*)\b|感觉怎么样|心情|你好吗|你點呀|感受|気持ち|元気|調子"#),
            (.preference, #"\b(?:favo[u]?rite|prefer|(?:what|which) .{0,35}(?:like|enjoy|want)|нравится|предпоч\w*|любим\w*)\b|最喜欢|喜欢什么|想要什么|最鍾意|鍾意咩|想要咩|何が好き|好きな|好み"#),
            (.next, #"\b(?:what (?:should|could|can|shall) we|what (?:would|will|could) you do|next step|what .{0,20} next|what do you suggest|how (?:can|should|could|would) we|how would you (?:handle|approach|solve|deal)|что дальше|что .{0,14}предлага\w*|как бы вы поступили)\b|下一步|怎么办|怎么处理|接下来|跟住點|點做好|點處理|どうしましょう|次に|どうすれば|どう対応"#),
            (.activity, #"\b(?:what (?:do|did) you (?:usually )?do|what are you (?:doing|working on)|what do you usually|чем .{0,12}занима\w*|что .{0,15}дела\w*)\b|做什么|干什么|做咩|何をします|何して|何をして"#),
            (.proposal, #"\b(?:shall we|can we|how about (?!you\b)|would you like|what if|does .+ work|would .+ (?:suit|work)|давай\w*|может|подойд\w*)\b|要不要|好吗|好不好|不如|好唔好|得唔得|ませんか|ましょうか|いかが"#),
            (.confirm, #"^(?:so[ ,]+)?(?:is|are|do|did|does|have|has|can|could|would|will|was|were|should|am|must) |^(?:ты|вы|это|есть ли|можно ли) |(?:吗|对吗|嗎|係咪|未|ですか|ますか)[?？]?$"#)
        ]
        return patterns.map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }
    }()

    static func classify(_ line: String) -> Self {
        let text = Wording.questionOnly(line) ?? line
        if Wording.asksName(text) || Wording.asksName(line) && Wording.key(text) == "whatisyours" { return .name }
        let range = NSRange(text.startIndex..., in: text)
        return rules.first { $0.1.firstMatch(in: text, range: range) != nil }?.0 ?? .detail
    }

    var key: String { "cue_" + rawValue }

    func objective(for question: String, lesson: Lesson) -> Int? {
        let topic = Wording.key(question)
        func mentions(_ words: [String]) -> Bool { words.contains(where: topic.contains) }
        let index: Int?
        switch (lesson.id, self) {
        case (1, .name): index = 0
        case (1, .ask): index = 1
        case (2, .place) where mentions(["live","city","город","жив","城市","住","街"]): index = 0
        case (2, .origin) where mentions(["country","стран","国","國"]): index = 1
        case (3, .count) where mentions(["number","номер","号码","電話","電話番号"]): index = 0
        case (4, .age): index = 2
        case (7, .choice), (7, .preference), (7, .proposal), (7, .detail):
            index = mentions(["snack","pastry","cake","croissant","somethingtoeat","закуск","перекус","点心","食","吃","軽食"]) ? 1 : nil
        case (10, .place) where mentions(["table","sofa","chair","стол","桌","枱","机"]): index = 2
        case (13, .place) where mentions(["going","travel","destination","куда","去哪","去邊","どこまで"]): index = 0
        case (13, .count) where mentions(["ticket","билет","票","切符","枚"]): index = 1
        case (13, .time) where mentions(["depart","leave","отправ","出发","出發","出発"]): index = 2
        case (16, .frequency): index = 1
        case (16, .preference) where mentions(["hobb","freetime","хобби","爱好","興趣","趣味"]): index = 0
        case (17, .time): index = 1
        case (17, .place): index = 2
        case (21, .feeling): index = 2
        case (25, .time) where mentions(["deliver","parcel","достав","投递","送","配達"]): index = 1
        case (25, .place) where mentions(["parcel","package","посыл","包裹","件","荷物"]): index = 2
        case (26, .time) where mentions(["call","звон","電話","电话"]): index = 2
        case (28, .time) where mentions(["start","begin","начал","开始","開始"]): index = 1
        case (28, .feeling): index = 0
        case (34, .compare), (35, .reason): index = 2
        case (35, .compare), (37, .description), (43, .compare): index = 0
        case (35, .preference): index = 1
        case (37, .place) where mentions(["last","lost","seen","последн","最后","上次","最後"]): index = 1
        case (46, .example): index = 1
        default: index = nil
        }
        return index
    }

    func caption(for question: String, lesson: Lesson, vocabulary: Vocabulary) -> String? {
        if let goals = vocabulary.objectives, let index = objective(for: question, lesson: lesson) {
            return goals[lesson.id - 1][index]
        }
        guard self != .detail else { return nil }
        return vocabulary[key]
    }
}
