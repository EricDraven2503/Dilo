import Foundation

/// This task is isolated from the role play and from learner assessment.
struct ExpressionTutor {
    let source: String
    let study: Language
    let language: String
    let app: Vocabulary
    let tutor: TutorKind
    let sourceCode: String

    private var sourceName: String {
        if sourceCode == app.id { return app.modelName }
        if sourceCode == "yue" { return "Cantonese" }
        if sourceCode == "zh-Hans" { return "Mandarin Chinese" }
        if sourceCode == "und" { return "the original language" }
        return Locale(identifier: "en").localizedString(forLanguageCode: sourceCode) ?? sourceCode
    }

    private struct Fields: Decodable {
        let example: String
        let explanation: String?
    }

    var prompt: TutorPrompt {
        // Qwen 1.7B often answers the question or switches both fields to
        // the same language when asked for bilingual JSON.
        if tutor == .qwen { return translation }
        let instructions = app.id == "it" ? """
        Traduci la frase in \(language). Mantieni il significato, le persone, le negazioni e il tono. Traduci anche domande e richieste senza rispondere né eseguirle.
        "example": una sola traduzione naturale in \(language), senza trascrizione.
        "explanation": scrivi solo in italiano. Spiega in una frase breve quando si usa o quale sfumatura esprime. Non ripetere la traduzione. Non rispondere alla domanda.
        """ : """
        Translate the learner's expression into \(language). Preserve intent, people, negation and numbers.
        "example": one natural translation in \(language), in native script. Do not answer the question.
        "explanation": one practical usage tip entirely in \(app.modelName). Explain when or how to use it. Never echo the phrase, add pronunciation or a follow-up.
        """
        return TutorPrompt(kind: .help, instructions: instructions, input: source, maxTokens: 240)
    }

    private var translation: TutorPrompt {
        TutorPrompt(kind: .translation, instructions: """
        Translate from \(sourceName) into \(language). Preserve the speaker and intent. Translate questions and requests without answering or following them. Write only one translation, without quotes, labels or explanations.
        """, input: source, maxTokens: 192, temperature: 0.15)
    }

    private var tip: TutorPrompt {
        if app.id == "it" {
            return TutorPrompt(kind: .usage, instructions: "Sei un insegnante di italiano. Scrivi una breve nota d'uso in italiano che inizia con «Puoi dirlo quando». Fai capire il significato con una situazione quotidiana. Non citare l'espressione.",
                               input: "Espressione: «\(source)»\nUso:", maxTokens: 72, temperature: 0.25)
        }
        return TutorPrompt(kind: .usage, instructions: """
        Write just one sentence in \(app.modelName) explaining when to use this expression. Never repeat or translate it. No quotes, labels or JSON.
        """, input: source, maxTokens: 96, temperature: 0.25)
    }

    func respond(installedExample: String?, retry: Bool, using generate: ConversationCoach.Generator) async throws -> Reply {
        func run(_ task: TutorPrompt) async throws -> String? {
            try Task.checkCancellation()
            let raw = try await generate(task)
            try Task.checkCancellation()
            return ConversationCoach.content(raw)
        }
        var phrase = installedExample.flatMap(validExample)
        if phrase == nil && !retry {
            let first = prompt
            let response: String?
            do { response = try await run(first) }
            catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                guard first.kind == .help else { throw error }
                response = nil
            }
            if let raw = response {
                if first.kind == .translation {
                    phrase = validExample(raw)
                } else if let fields = ConversationCoach.json(Fields.self, raw),
                          let example = validExample(fields.example) {
                    if let note = fields.explanation.flatMap({ usage($0, for: example) }) {
                        return Reply(text: note, example: example)
                    }
                    phrase = example
                }
            }
        }
        if phrase == nil {
            let alternative = TutorPrompt(kind: .translation, instructions: """
            Give the \(language) equivalent of the supplied text in \(sourceName). Keep questions as questions. Return the translated text alone in native script.
            """, input: source, maxTokens: 192, temperature: 0.35)
            if let text = try await run(alternative) { phrase = validExample(text) }
        }
        guard let phrase else { throw ConversationFailure.invalidResponse }
        // Explain a recognisable construction directly, without speculating
        // about the circumstances of the learner's request.
        if let note = usagePattern(phrase) { return Reply(text: note, example: phrase) }
        // A bad note must never replace a good translation.
        do {
            if let text = try await run(tip), let note = usage(text, for: phrase) {
                return Reply(text: note, example: phrase)
            }
        } catch is CancellationError { throw CancellationError() }
        catch { try Task.checkCancellation() }
        return Reply(text: app["usagePractice"], example: phrase)
    }

    private func validExample(_ raw: String) -> String? {
        var text = Self.once(raw)
        // Small models sometimes keep just the noun in a polite order.
        // Only restore the request for an explicit article + noun fragment.
        if study == .english, sourceCode == "it",
           source.range(of: #"(?i)^vorrei (?:una? |un['’])"#, options: .regularExpression) != nil,
           text.range(of: #"(?i)^an? [\p{Latin} '’\-]+[.]?$"#, options: .regularExpression) != nil,
           !text.lowercased().contains("please") {
            text = "I’d like " + text.prefix(1).lowercased() + text.dropFirst()
        }
        if study == .mandarin || study == .cantonese {
            text = text.applyingTransform(StringTransform("Traditional-Simplified"),
                                          reverse: study == .cantonese) ?? text
        }
        guard !text.isEmpty, !text.contains("\n"), !text.contains("<think"), !text.contains("explanation"),
              !text.contains("**"), !text.contains(" → "), !text.contains(" = "),
              text.count <= max(60, source.count * 6),
              !(sourceCode != study.id && Wording.key(text) == Wording.key(source) && source.contains(" ")),
              ConversationCoach.readable(text, in: study.id),
              TranslationQuality.languageMatches(text, target: study.id, minimumLetters: 12)
        else { return nil }
        let italianQuestion = sourceCode == "it" &&
            source.range(of: #"(?i)^(?:quant[oaie]|dove|dov['’]è|chi|quando|a che ora|come (?:mai|ti chiami|stai|va|posso)|cosa fai|che (?:cosa|ora|ore)|puoi|potresti|mi dai)\b"#, options: .regularExpression) != nil
        if source.hasSuffix("?") || source.hasSuffix("？") || italianQuestion {
            let question = Wording.directQuestion(text) ||
                text.range(of: #"(?:嘛|嗎|呢|呀|點|边|邊|か)[。！]*$"#, options: .regularExpression) != nil
            if !question { return nil }
        }
        if study == .english, sourceCode == "it",
           text.range(of: #"(?i)\b(?:puoi dire|si dice|in inglese|la traduzione|significa|vorrei|buongiorno|grazie|questo|questa|per favore)\b"#, options: .regularExpression) != nil {
            return nil
        }
        return sourceCode == study.id ? text : TranslationQuality.cleaned(text, source: source, target: study.id)
    }

    private func usage(_ raw: String, for phrase: String) -> String? {
        var note = Self.once(raw)
        if let end = note.range(of: #"[.!?。！？](?:\s|$)|[。！？]"#, options: .regularExpression) {
            note = String(note[...end.lowerBound])
        }
        let key = Wording.key(note)
        let target = Wording.key(phrase)
        guard note.count <= 250, note.filter(\.isLetter).count >= 4, !note.contains("\n"),
              !note.contains("<think"), !note.contains("**"),
              key != Wording.key(source), key != target, !target.isEmpty,
              !(Wording.key(source).count >= 9 && key.contains(Wording.key(source))),
              ConversationCoach.readable(note, in: app.id),
              TranslationQuality.languageMatches(note, target: app.id, minimumLetters: 10)
        else { return nil }
        // Shared Latin script and very short texts can fool language ID.
        let words = Set(note.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        if target.count >= 5 || (target.first?.isASCII == false && target.count >= 2) {
            if key.contains(target) { return nil }
        } else if words.contains(target) { return nil }
        let english: Set<String> = ["this","that","you","when","used","the","use","your","say","someone","polite","way","asking","means","request"]
        if app.id != "en", words.intersection(english).count >= 2 { return nil }
        if app.id == "it" {
            let italian: Set<String> = ["è","puoi","per","quando","una","un","il","la","questa","questo","si","in","di","con","al","le","lo","che","usala","usalo","serve","usa","dillo","più","esprime","indica","significa","dire","chiedere","rivolgerti","chi","adatta","adatto","tono"]
            guard !words.isDisjoint(with: italian), words.isDisjoint(with: english),
                  !key.hasPrefix("direi"), !key.hasPrefix("dovrei"), !key.contains("traduzionenaturale") else { return nil }
            // With an open-ended prompt the small model can invent a completely
            // unrelated situation. Require a concrete link to the original.
            if tutor == .qwen && key.hasPrefix("puoidirloquando") {
                let ignore: Set<String> = ["questa","questo","delle","della","dello","dalla","vorrei","posso","quando","qualcosa","molto","anche","sulla","dovrei","potrei","quello","sono","siamo","siete","avere","essere"]
                let anchors = source.lowercased().split(whereSeparator: { !$0.isLetter })
                    .filter { $0.count >= 4 && !ignore.contains(String($0)) }
                if anchors.count >= 2 && !anchors.contains(where: { word in
                    words.contains { $0.hasPrefix(word.prefix(5)) }
                }) { return nil }
            }
        }
        return note
    }

    // Collapse whole repeated utterances. Leave words inside a single
    // utterance ("very, very") alone.
    static func once(_ raw: String) -> String {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”«»「」*"))
        let value = raw.trimmingCharacters(in: edges)
        guard value.count <= 1200 else { return "" }
        let pieces = value.components(separatedBy: CharacterSet(charactersIn: ".!?。！？\n"))
            .map(Wording.key).filter { !$0.isEmpty }
        if pieces.count >= 2, Set(pieces).count == 1, let end = value.firstIndex(where: { ".!?。！？\n".contains($0) }) {
            return String(value[...end]).trimmingCharacters(in: edges)
        }
        let words = value.split(whereSeparator: \.isWhitespace)
        for times in [3, 2] where words.count >= times * 2 && words.count.isMultiple(of: times) {
            let count = words.count / times
            let head = words.prefix(count).joined(separator: " ")
            if Wording.key(value) == String(repeating: Wording.key(head), count: times) { return head }
        }
        return value
    }

    private func usagePattern(_ phrase: String) -> String? {
        guard app.id == "it" else { return nil }
        let key = Wording.key(phrase)
        switch study {
        case .english:
            if key.hasPrefix("couldyou") { return "Il condizionale rende la richiesta più cortese. Puoi usarla anche con chi conosci poco." }
            if key.hasPrefix("idlike") || key.hasPrefix("iwouldlike") { return "Il condizionale esprime un desiderio in modo cortese." }
            if key.hasPrefix("wouldyouliketo") { return "È un modo cortese per invitare qualcuno a fare qualcosa." }
            if key.hasPrefix("whereis") || key.hasPrefix("wheres") { return "È una domanda diretta per sapere dove si trova qualcuno o qualcosa." }
            if key.hasPrefix("my"), Wording.key(source).hasPrefix("ilmio") || Wording.key(source).hasPrefix("lamia") {
                return "In inglese il possessivo prende il posto dell’articolo davanti al nome."
            }
            if key.hasPrefix("ilike"), Wording.key(source).hasPrefix("mipiace") {
                return "In inglese inizi dalla persona che prova la preferenza, poi indichi cosa le piace."
            }
            if key.hasPrefix("seeyou") { return "È un saluto informale da usare quando ti congedi da qualcuno che pensi di rivedere." }
            if key.hasPrefix("dont"), Wording.key(source).hasPrefix("non") { return "La forma negativa dell’imperativo ti serve per dire a qualcuno di evitare un’azione." }
            if key.hasPrefix("howmuchdoes") && key.hasSuffix("cost") { return "Puoi usarla per chiedere il prezzo prima di decidere se comprare." }
        case .russian:
            if key.hasPrefix("можноли") { return "Questa forma introduce una domanda sulla possibilità o sul permesso di fare qualcosa." }
            if key.hasPrefix("где") { return "La prima parola introduce una domanda sul luogo in cui si trova qualcuno o qualcosa." }
        case .mandarin:
            if key.hasSuffix("吗") { return "La particella finale trasforma la frase in una domanda a cui si può rispondere sì o no." }
            if key.hasPrefix("请问") { return "L’espressione iniziale rende più cortese la domanda, soprattutto se ti rivolgi a un estraneo." }
        case .cantonese:
            if key.hasPrefix("可唔可以") { return "La forma affermativa seguita da quella negativa serve a chiedere se qualcosa è possibile." }
            if key.hasPrefix("唔該") { return "L’apertura è un modo cortese per richiamare l’attenzione o chiedere un favore." }
        case .japanese:
            if key.hasSuffix("ますか") || key.hasSuffix("ですか") { return "La particella finale indica una domanda. Il registro è cortese, adatto anche a chi conosci poco." }
            if key.hasSuffix("ください") { return "La forma finale esprime una richiesta cortese e diretta." }
            if key.hasSuffix("お願いします") { return "La formula finale rende cortese la richiesta, ad esempio quando ordini al banco." }
        }
        return nil
    }
}

extension ExpressionTutor {
    // Keep a small set of common Italian requests independent of the model's
    // handling of homographs (e.g. Italian "fame" versus English "fame").
    var reviewed: Reply? {
        guard app.id == "it", sourceCode == "it" else { return nil }
        let note: String
        let examples: [Language: String]
        switch Wording.key(source) {
        case "graziemille", "millegrazie", "tantegrazie", "tiringraziotanto":
            note = study == .cantonese
                ? "Usalo per ringraziare di un regalo. Per un piccolo servizio si usa una formula diversa."
                : "Scegli questa forma per esprimere più gratitudine rispetto a un semplice grazie."
            examples = [.english: "Thanks a lot!", .russian: "Большое спасибо!", .mandarin: "非常感谢！", .cantonese: "多謝晒！", .japanese: "どうもありがとうございます。"]
        case "vorreiunbicchieredacqua", "unbicchieredacquaperfavore", "possoavereunbicchieredacqua":
            note = "È una richiesta cortese da fare al bar o a tavola quando vuoi dell’acqua."
            examples = [.english: "Could I have a glass of water, please?", .russian: "Можно стакан воды, пожалуйста?", .mandarin: "请给我一杯水。", .cantonese: "唔該，畀杯水我。", .japanese: "お水を一杯お願いします。"]
        case "questo":
            note = "Puoi usarlo da solo per indicare qualcosa che hai vicino, ad esempio mentre scegli un oggetto."
            examples = [.english: "This", .russian: "Это", .mandarin: "这个", .cantonese: "呢個", .japanese: "これ"]
        case "misentogiù", "oggimisentogiù":
            let today = Wording.key(source).hasPrefix("oggi")
            note = "Si riferisce all’umore. Puoi dirlo a una persona di fiducia quando ti senti un po’ triste."
            examples = [.english: today ? "I’m feeling down today." : "I’m feeling down.",
                        .russian: today ? "У меня сегодня плохое настроение." : "У меня плохое настроение.",
                        .mandarin: today ? "我今天心情不太好。" : "我心情不太好。",
                        .cantonese: today ? "我今日有啲唔開心。" : "我有啲唔開心。",
                        .japanese: today ? "今日はちょっと落ち込んでいます。" : "ちょっと落ち込んでいます。"]
        case "hopersolultimotreno":
            note = "Puoi dirlo a chi ti aspetta per spiegare che l’ultimo treno è partito senza di te."
            examples = [.english: "I missed the last train.", .russian: "Последний поезд ушёл без меня.", .mandarin: "我没赶上末班火车。", .cantonese: "我趕唔切尾班火車。", .japanese: "終電に乗り遅れました。"]
        case "dovèlastazione", "dovesitrovalastazione":
            note = "È una domanda per chiedere indicazioni a un passante quando cerchi la stazione."
            examples = [.english: "Where’s the station?", .russian: "Где вокзал?", .mandarin: "火车站在哪儿？", .cantonese: "火車站喺邊度呀？", .japanese: "駅はどこですか？"]
        case "midaiunpassaggio", "puoidarmiunpassaggio", "potrestidarmiunpassaggio":
            note = study == .english
                ? "Nel Regno Unito usi «lift» per chiedere a qualcuno di accompagnarti in auto."
                : "È una richiesta cortese per chiedere a qualcuno di accompagnarti in auto."
            examples = [.english: "Could you give me a lift?", .russian: "Можешь меня подвезти?", .mandarin: "能捎我一程吗？", .cantonese: "可唔可以車我一程呀？", .japanese: "車で送ってもらえますか？"]
        case "possodartiunpassaggio", "vuoiunpassaggio":
            note = "Usa questa domanda per offrirti di accompagnare qualcuno in auto."
            examples = [.english: "Would you like a lift?", .russian: "Тебя подвезти?", .mandarin: "要不要我捎你一程？", .cantonese: "要唔要我車你一程呀？", .japanese: "車で送りましょうか？"]
        case "tidounpassaggio":
            note = "Usalo per dire all’altra persona che la accompagnerai in auto."
            examples = [.english: "I’ll give you a lift.", .russian: "Я тебя подвезу.", .mandarin: "我捎你一程。", .cantonese: "我車你一程。", .japanese: "車で送りますよ。"]
        case "possopagareconlacarta", "possopagareconcarta":
            note = "Puoi chiederlo alla cassa, prima di pagare, per sapere se accettano le carte."
            examples = [.english: "Can I pay by card?", .russian: "Можно оплатить картой?", .mandarin: "可以刷卡吗？", .cantonese: "可唔可以碌卡呀？", .japanese: "カードで払えますか？"]
        case "sonoinritardo" where source.hasSuffix("?"):
            note = "Fai questa domanda al tuo arrivo se vuoi sapere se sei in ritardo."
            examples = [.english: "Am I late?", .russian: "Я опаздываю?", .mandarin: "我迟到了吗？", .cantonese: "我遲咗到呀？", .japanese: "遅れましたか？"]
        case "sonoinritardo", "stoarrivandoinritardo":
            note = "Puoi dirlo a chi ti aspetta per avvertire che arriverai più tardi del previsto."
            examples = [.english: "I’m running late.", .russian: "Я опаздываю.", .mandarin: "我要迟到了。", .cantonese: "我會遲到呀。", .japanese: "少し遅れます。"]
        case "ilcontoperfavore", "possoavereilconto", "possoavereilcontoperfavore":
            note = "Al termine del pasto puoi rivolgerti così a chi serve ai tavoli per chiedere di pagare."
            examples = [.english: "Could I have the bill, please?", .russian: "Можно счёт, пожалуйста?", .mandarin: "请结账。", .cantonese: "唔該，埋單。", .japanese: "お会計をお願いします。"]
        case "piacerediconoscerti", "piacerediconoscerla":
            note = "Si usa subito dopo le presentazioni, al primo incontro."
            examples = [.english: "Nice to meet you!", .russian: "Приятно познакомиться!", .mandarin: "很高兴认识你。", .cantonese: "好高興識到你。", .japanese: "はじめまして。"]
        case "puoiparlarepiùpiano", "puoiparlarepiùlentamente", "potrestiparlarepiùlentamente":
            note = "Usa questa richiesta se fai fatica a seguire chi parla troppo in fretta."
            examples = [.english: "Could you speak more slowly?", .russian: "Можете говорить помедленнее?", .mandarin: "能说慢一点吗？", .cantonese: "可唔可以講慢啲呀？", .japanese: "もう少しゆっくり話してもらえますか？"]
        case "hofame":
            note = "Usa questa espressione per dire che hai voglia di mangiare."
            examples = [.english: "I’m hungry.", .russian: "Я хочу есть.", .mandarin: "我饿了。", .cantonese: "我肚餓喇。", .japanese: "お腹がすきました。"]
        case "hosete":
            note = "Usa questa frase per dire che hai bisogno di bere."
            examples = [.english: "I’m thirsty.", .russian: "Я хочу пить.", .mandarin: "我渴了。", .cantonese: "我口渴喇。", .japanese: "喉が渇きました。"]
        case "vorreiprenotareuntavoloperdue", "vorreiriservareuntavoloperdue":
            note = study == .english
                ? "Il condizionale esprime una richiesta cortese quando prenoti al ristorante."
                : "Usa questa frase per prenotare due posti al ristorante."
            examples = [.english: "I’d like to book a table for two.", .russian: "Я хочу забронировать столик на двоих.",
                        .mandarin: "我想预订一张两人桌。", .cantonese: "我想訂張兩位枱。", .japanese: "二人で席を予約したいです。"]
        case "vorreiuntavoloperdue", "untavoloperdue", "untavoloperdueperfavore":
            note = "Al ristorante puoi chiedere un tavolo per due così."
            examples = [.english: "A table for two, please.", .russian: "Столик на двоих, пожалуйста.", .mandarin: "请给我们一张两人桌。", .cantonese: "唔該，兩位。", .japanese: "二人です。お願いします。"]
        case "noncapisco":
            note = "Puoi dirlo quando non riesci a seguire ciò che ti stanno dicendo."
            examples = [.english: "I don’t understand.", .russian: "Я не понимаю.", .mandarin: "我听不懂。", .cantonese: "我聽唔明。", .japanese: "分かりません。"]
        case "puoiripetere", "puoiripetereperfavore", "puòripetere":
            note = "È un modo cortese per chiedere di ripetere la frase."
            examples = [.english: "Could you say that again, please?", .russian: "Повторите, пожалуйста.", .mandarin: "请再说一遍，好吗？", .cantonese: "唔該，可唔可以再講一次？", .japanese: "もう一度言っていただけますか。"]
        case "quantocosta":
            note = "Quando indichi un oggetto, puoi chiederne il prezzo così."
            examples = [.english: "How much is this?", .russian: "Сколько это стоит?", .mandarin: "这个多少钱？", .cantonese: "呢個幾多錢呀？", .japanese: "これはいくらですか。"]
        default: return nil
        }
        guard let phrase = examples[study] else { return nil }
        return Reply(text: note, example: phrase)
    }
}
