import Foundation

/// A citation proves who spoke. Only a few speech acts can also be checked
/// mechanically. Leave open answers and unfamiliar wording to the examiner.
enum SkillEvidence {
    enum Fit { case clear, possible, unrelated }

    // Outside a matching question, a fact on its own isn't evidence that the
    // learner connected two ideas or justified a choice. Short answers such
    // as "It's raining" can still be a perfectly good direct reply to "Why?".
    static func supports(_ cue: QuestionCue?, in pair: ReviewPage.Exchange, skill: Int) -> Bool {
        guard pair.objective != skill else { return true }
        switch cue {
        case .reason:
            if QuestionCue.classify(pair.partner) == .reason { return true }
            return pair.learner.range(of: #"(?i)\b(?:because|so|since|as|for|due to|that's why|which is why|to keep|that way|means|reason|потому|ведь|чтобы|так как|поэтому|из-за)\b|因为|所以|因為|因此|為咗|先至|から|ので|ため|ように"#, options: .regularExpression) != nil
        case .ask:
            return Wording.directQuestion(pair.learner) || Wording.reciprocal(pair.learner) ||
                pair.learner.range(of: #"(?i)\b(?:please|i'd like|i need|may i|can i|could i|tell me|прошу|хотел\w*|можно|пожалуйста|подскажите)\b|请|請|我想|唔該|幾|吗|多少|お願い|ください"#, options: .regularExpression) != nil
        default: return true
        }
    }

    // Only use context preceding this answer. A later prompt may contain the
    // very words whose relevance we are trying to check.
    static func contextualFit(_ cue: QuestionCue?, pair: ReviewPage.Exchange, skill: Int,
                              pairs: [ReviewPage.Exchange], language: Language) -> Fit {
        guard pair.objective == skill else { return .possible }
        let earlier = pairs.prefix { $0.number < pair.number }.map { $0.partner + " " + $0.learner }
        let topic = DialogueContext.keywords((earlier + [pair.partner]).joined(separator: " "))
        let common = ["his", "her", "our", "your", "their", "who", "from", "this", "into", "then", "just", "there",
                      "these", "those", "but", "not", "has", "had", "would", "could", "should", "can", "may", "will",
                      "more", "than", "with", "some", "about", "like", "want", "one", "also", "now", "yesterday"]
        let shared = DialogueContext.keywords(pair.learner).intersection(topic).subtracting(common)
        if shared.isEmpty && !Wording.directQuestion(pair.learner) {
            // An isolated report of someone else's past activity cannot by
            // itself establish an unrelated request, plan, opinion or decision.
            let report = #"(?i)(?:\b(?:yesterday|last (?:week|year|night|month)|days ago|вчера|на прошлой неделе)\b|昨天|上周|上週|尋日|上個禮拜|昨日|先週)"#
            let personal = #"(?i)\b(?:i|we|you|me|us|because|since|why|so|я|мы|вы|ты|поэтому|потому)\b|我们|我哋|你|您|因为|因為|私|僕|ので|から"#
            if ![.description, .activity, .example, .person, .feeling, .time, .frequency, .duration].contains(cue),
               pair.learner.range(of: report, options: .regularExpression) != nil,
               pair.learner.range(of: personal, options: .regularExpression) == nil {
                return .unrelated
            }
        }
        // A connected answer with the expected speech act is preferable to a
        // second model trying to interpret an isolated sentence from a story.
        if corroborates(cue, pair: pair) { return .clear }
        if shared.count >= 2 && LessonPlan.sameTopic(pair.learner, as: pair.partner, language: language) { return .clear }
        if !shared.isEmpty, let cue, [.next, .clarify, .detail, .opinion, .reason].contains(cue),
           pair.learner.range(of: #"(?i)\b(?:i|we|let's|each other|я|мы|давайте)\b|我们|我哋|大家|私|一緒"#, options: .regularExpression) != nil,
           Wording.key(pair.learner).count >= 24 { return .clear }
        return .possible
    }

    // This is only a tie-breaker for an exact quote which the examiner has
    // already approved. It cannot create new credit, or validate an aside.
    private static func corroborates(_ cue: QuestionCue?, pair: ReviewPage.Exchange) -> Bool {
        let line = pair.learner.lowercased().replacingOccurrences(of: "’", with: "'")
        func has(_ pattern: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }
        switch cue {
        case .time:
            return !Wording.times(in: line).isEmpty ||
                has(#"\b(?:started|began|начал\w*|началось)\b.{0,32}\b(?:after|before|yesterday|ago|last|вчера|после|назад)\b|昨天.{0,12}开始|尋日.{0,12}開始|昨日.{0,12}から"#) ||
                has(#"\b(?:at|around|before|after|by) (?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|noon|midnight)\b|\bв (?:час|два|три|четыре|пять|шесть|семь|восемь|девять|десять)\b|[一二三四五六七八九十两兩][点點時]"#)
        case .place:
            return has(#"\b(?:leave|put|drop|meet|find|place|wait)\b.{0,40}\b(?:at|in|on|near|by|with|under|outside|inside|beside)\b|(?:остав|полож|встрет)\w* (?:у|в|на|с)|放在|放喺|擺喺|に置|で会"#)
        case .ask:
            return Wording.directQuestion(line) &&
                (QuestionCue.classify(pair.partner) == .ask ||
                 has(#"\b(?:can i|could i|may i|do you|would you|could you|можно|ты играешь|вы играете)\b|你会|你會|你有冇|可唔可以|可以吗|ますか|いいですか"#))
        case .example:
            return has(#"\b(?:for example|for instance|last (?:week|year|month) i|once i|к примеру|например)\b|比如|例如|好似|例えば"#)
        case .next, .proposal:
            return decision(line) && has(#"\b(?:tomorrow|tonight|together|instead|first|then|next|after|before|завтра|сначала|потом|вместе)\b|明天|聽日|一齐|一齊|然后|然後|明日|一緒|代わり"#)
        case .reason:
            return has(#"\b(?:because|so (?:that|i|we)|that's why|which is why|потому что|поэтому)\b|因为|因為|所以|からです|ためです"#)
        default: return false
        }
    }

    static func fit(_ pair: ReviewPage.Exchange, skill: Int, request: TutorRequest) -> Fit {
        let line = pair.learner.folding(options: .widthInsensitive, locale: nil)
            .lowercased().replacingOccurrences(of: "’", with: "'")
        let prompted = pair.objective == skill
        let key = Wording.key(line)
        func has(_ pattern: String) -> Bool {
            line.range(of: pattern, options: .regularExpression) != nil
        }
        let question = Wording.directQuestion(line) || Wording.reciprocal(line)
        let yes = ["yes","yesplease","sure","perfect","ok","okay","thatsfine","thatworks","да","хорошо","подходит",
                   "好","好的","可以","行","係","得","得呀","好呀","はい","大丈夫です","お願いします"].contains(key)
        if pair.justAskingForHelp || key.isEmpty { return .unrelated }
        if !ConversationCoach.readable(line, in: request.language.id) && !line.contains(where: \.isNumber) {
            // A proper name may be in a different alphabet.
            if line.count > 28 { return .unrelated }
        }
        switch (request.lesson, skill) {
        case (7, 3):
            if has(#"\bhow much (?:sugar|milk|cream|water|ice|time|coffee|tea)\b"#) &&
                !has(#"\b(?:cost|pay|charge|price)\b"#) { return .unrelated }
            let price = has(#"\b(?:how much|price|costs?|total|how expensive|how many (?:pounds|dollars|euros)|what do i owe|what['s ]+the damage|сколько|цен[ауы]|стоимость|поч[её]м|сумм[ау])\b|多少钱|多少錢|几块|幾多|幾錢|几钱|价钱|價錢|总价|總價|いくら|おいくら|何円|値段|金額"#)
            guard price else { return .unrelated }
            return question || has(#"how much|сколько|поч[её]м|多少|幾錢|幾多|いくら|何円|price please|цену|値段を教え"#) ? .clear : .possible
        case (7, 1):
            let size = has(#"\b(?:small|large|medium|regular|big|tall|little|маленьк\w*|средн\w*|больш\w*)\b|[小中大]杯|[小中大]份|細杯|[sml]サイズ|小さ[いめ]|大き[いめ]"#)
            let drink = has(#"\b(?:tea|coffee|water|juice|soda|espresso|latte|cappuccino|cola|milk|lemonade|chocolate|чай|чая|кофе|сок\w*|вод\w*|латте|капучино)\b|茶|咖啡|水|果汁|可乐|可樂|コーヒー|ジュース|ラテ"#)
            if size && drink { return .clear }
            if yes { return prompted ? .possible : .unrelated }
        case (7, 2):
            let order = has(#"please|i'd like|i want|i'll (?:take|have)|can i have|пожалуйста|можно|дайте|возьму|我要|还要|想要|唔該|ください|お願い"#)
            let snack = has(#"\b(?:sandwich\w*|croissant|muffin|toast|cake|cookie|pastry|biscuit|bun|scone|круассан\w*|бутерброд\w*|пирож\w*|сэндвич\w*|булочк\w*)\b|三明治|三文治|面包|麵包|蛋糕|牛角包|サンドイッチ|ケーキ|クロワッサン"#)
            if snack && (order || prompted && key.count < 20 && !question) { return .clear }
        case (9, 3), (16, 3):
            guard question || has(#"\b(?:tell me|do you|what about|любишь|нравится|тебе|твой)\b|你|您|好き|趣味"#) else { return .unrelated }
            if Wording.reciprocal(line) { return prompted ? .clear : .possible }
            if request.lesson == 9 && prompted && question &&
                has(#"\b(?:you|your|ты|вы|вам|тебе)\b|你|您|好き|好み"#) &&
                has(#"\b(?:like|enjoy|eat|prefer|favou?rite|love|taste|люб\w*|нрав\w*|предпоч\w*)\b|喜欢|喜歡|鍾意|食|吃|好き|好み"#) {
                return .clear
            }
        case (4, 3), (13, 2):
            if line.contains(where: \.isNumber) || has(#"\b(?:one|two|three|four|five|six|seven|eight|nine|ten|один|одну|два|две|три|четыре|пять|лет|года|years? old)\b|[一二三四五六七八九十两兩](?:岁|歲|歳|张|張|枚|人)"#) {
                return prompted ? .clear : .possible
            }
        case (23, 2):
            if has(#"\b(?:centimet\w*|millimet\w*|inches|inch|cm|shorter|shorten|trim|сантиметр\w*|короче|покороче|см)\b|厘米|公分|短[一啲點]|センチ|ミリ|短く"#) { return .clear }
        case (23, 3):
            let accept = yes || has(#"\b(?:fine|works?|agreed|agree|acceptable|okay|fair|reasonable|sounds good|deal|afford|go ahead|happy with|price|costs?|pounds?|dollars?|euros?|цен\w*|подхо\w*|устраива\w*|соглас\w*|руб\w*|хорошо)\b|[€£$]|可以|没问题|沒問題|得[呀嘅]|價|价|[块元蚊円]|大丈夫|構いません|いいです|結構です|了解|お願い"#)
            if !accept { return line.contains(where: \.isNumber) ? .possible : .unrelated }
            return prompted && !question ? .clear : .possible
        case (43, 2):
            if has(#"\b(?:arrive|reach|be there|be in|deadline|by noon|no later|успеть|прибы\w*|приеха\w*)\b|到达|赶到|趕到|到埗|までに|着く|到着"#) { return .clear }
        case (43, 3):
            let route = has(#"\b(?:direct|earlier|later|express|route|train|bus|connection|change trains|option|поезд\w*|прям\w*|пересад\w*|маршрут\w*|вариант\w*)\b|直达|直達|直通|換乘|转车|轉車|班車|班车|列車|乗り換え|電車|ルート"#)
            if route && (prompted || decision(line)) { return .clear }
            if !decision(line) && !(prompted && (yes || line.count < 25 || !Wording.times(in: line).isEmpty)) { return .unrelated }
        case (67, 2):
            if has(#"\b(?:reliab\w*|last longer|durab\w*|над[её]ж\w*)\b|可靠|耐用|信頼|長持ち"#) &&
                has(#"\b(?:waste|discard\w*|environment\w*|landfill|carbon|отход\w*|экологи\w*)\b|环境|環境|浪费|浪費|垃圾|廃棄|ごみ"#) { return .clear }
        case (67, 3):
            if !decision(line) && !has(#"\b(?:repair\w*|replac\w*|new one|buy|fix|ремонт\w*|замен\w*|куп\w*)\b|修|换|換|买|買"#) { return .unrelated }
            if decision(line) && has(#"\b(?:because|as|since|given|despite|unless|so|although|ведь|потому|чтобы|хотя)\b|因为|因為|所以|雖然|虽然|から|ため|ので"#) { return .clear }
        case (100, 3):
            let timing = has(#"\b(?:by|before|after|until|daily|every (?:day|week|month)|each (?:day|week|month)|noon|midnight|tomorrow|tonight|next|week\w*|(?:mon|tues|wednes|thurs|fri|satur|sun|to)day|deadline|к|до|завтра|кажд\w*|недел\w*|понедельник\w*|вторник\w*|сред[уе]|четверг\w*|пятниц\w*)\b|\d|[日月火水木金土]曜|星期|[週周]|明天|聽日|每天|每日|每次|之前|以前|明日|まで|毎"#)
            let responsibility = has(#"\b(?:i|we|you|he|she|they|both|each of us|our|my|your|я|мы|ты|вы|оба|кажд\w*)\b|我|你|您|负责|負責|大家|私|僕|担当|お互い|それぞれ"#)
            guard timing && responsibility else { return .unrelated }
            if prompted && decision(line) { return .clear }
        default: break
        }
        // Longer comparisons and conditional proposals are easily mistaken
        // for evasive answers by a binary classifier. Look for both the
        // requested speech act and a link to what was actually asked.
        if prompted && request.band.index >= Band.b1.index {
            let question = pair.partner.lowercased()
            let contrast = has(#"\b(?:but|whereas|while|instead|rather|than|versus|vs|но|зато|хотя|чем|однако)\b|但是|不过|不過|但|而|相比|より|一方|けど|ですが"#)
            if contrast && LessonPlan.sameTopic(line, as: question, language: request.language) {
                return .clear
            }
            let negotiation = #"\b(?:propose|concessions?|compromise|offer|negotiate|предлож\w*|уступ\w*)\b|提议|提議|让步|讓步|提案|譲歩"#
            if question.range(of: negotiation, options: .regularExpression) != nil &&
               has(negotiation) &&
               has(#"\b(?:both|each|provided|in return|in exchange|on condition|as long as|if you|взамен|если|обе\w*)\b|如果|双方|雙方|只要|お互い|双方|なら"#) { return .clear }
        }
        return .possible
    }

    private static func decision(_ line: String) -> Bool {
        line.range(of: #"\b(?:(?:i|we)(?:'ll|'d| would| will| choose| prefer| want| decided| have decided)|let's|my choice|choose|выбира\w*|решил\w*|буду|предпоч\w*|возьму|поеду)\b|我(?:会|會|想|决定|決定|选|揀|要)|決め|にします|選び|します|ましょう"#,
                   options: .regularExpression) != nil
    }
}
