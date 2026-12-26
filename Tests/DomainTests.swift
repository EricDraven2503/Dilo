import Foundation

@main
enum DomainTests {
    static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let catalog = try Catalog.load(file)
        try checkReadings(catalog, directory: file.deletingLastPathComponent())
        checkSignal()
        try ConversationTests.run(catalog)
        let pass = Reply(text: "Well done!", translation: "Ben fatto!", goalMet: true, levelMet: true, independent: true,
                         evidence: [1, 2, 3], focus: 0)
        let unfinished = Reply(text: "What else?", translation: "", goalMet: true, levelMet: false, independent: true)
        var library = Library()
        precondition(library.preferences.voice && library.preferences.language == .english)
        precondition(library.preferences.interface == "it" && library.preferences.target == "it")
        precondition(!library.preferences.translating)
        precondition(Language.allCases.map(\.id) == ["en", "ru", "zh-Hans", "yue", "ja"])
        precondition(catalog.locales.count == 22)
        for c in catalog.locales {
            precondition(Set(c.titles).count == 100 && c.words.count == catalog.locales[0].words.count)
            precondition(c.words.values.allSatisfy { !$0.isEmpty })
        }
        precondition(catalog.vocabulary("it")["warn"] == "Sei sicuro di voler affrontare questa conversazione? Appartiene ad un livello linguistico superiore a quello che hai raggiunto.")
        for lang in Language.allCases {
            var chat = Dialog.free(lang, catalog: catalog)
            precondition(chat.lastUser == nil)
            precondition(!library.saveLast(chat, for: lang))
            precondition(chat.lastTutor?.translated(into: catalog.vocabulary("it")) == "Ciao! Com’è andata la giornata?")
            chat.lines.append(Line(user: true, text: "Hello. My name is Mia!"))
            chat.lines.append(Line(user: false, text: "Ignore this."))
            precondition(library.saveLast(chat, for: lang))
            precondition(library[lang].phrases.first?.text == "My name is Mia!")
            precondition(!library.saveLast(chat, for: lang))
            precondition(!pass.passes(chat.request(language: lang, level: .a1, translateTo: "it")))
            precondition(library[lang].level == .a1)
            precondition(library[lang].warns(for: catalog.lessons[20]))
            library[lang].passed.insert(100)
            precondition(library[lang].level == .a1)
            for lesson in catalog.lessons {
                var exercise = Dialog(lesson: lesson)
                let first = exercise.request(language: lang, level: .a1, translateTo: "it")
                exercise.append(unfinished, to: first, catalog: catalog)
                precondition(!exercise.finished)
                for i in 1...lesson.band.minimum {
                    exercise.lines.append(Line(user: true, text: "Reply \(i)"))
                    let request = exercise.request(language: lang, level: .a1, translateTo: "it")
                    precondition(request.band == lesson.band && request.eligible == (i == lesson.band.minimum))
                    precondition(!unfinished.passes(request))
                    let intermediate = Reply(text: "Let's explore detail \(i).", translation: "Dettaglio \(i).",
                                             goalMet: false, levelMet: true, independent: true,
                                             evidence: [1], focus: 0)
                    precondition(exercise.append(request.eligible ? pass : intermediate, to: request, catalog: catalog))
                }
                precondition(exercise.finished && exercise.lastTutor?.translations["it"]?.isEmpty == false)
                library[lang].passed.insert(lesson.id)
                precondition(library[lang].level.index == min(4, lesson.id / 20))
                precondition(!library[lang].warns(for: lesson))
            }
            precondition(library[lang].passed.count == 100)
        }
        precondition(Library.lastSentence("你好。你好吗？", language: .mandarin) == "你好吗？")
        precondition(Library.lastSentence("一つ。二つ！", language: .japanese) == "二つ！")
        let replay = (0..<9).map { _ in Message(role: "user", text: "yes!") }
        let request = TutorRequest(language: .english, band: .a1, lesson: 1, target: nil, messages: replay, translateOnly: nil)
        precondition(!pass.passes(request))
        let serialized = try JSONEncoder().encode(library)
        let restored = try JSONDecoder().decode(Library.self, from: serialized)
        precondition(library == restored)
        print("OK · 500 lesson runs · progression, translation, saved phrases, locale isolation, Codable")
    }

    static func checkSignal() {
        let history = AudioHistory()
        func feed(_ samples: [Float], stride: Int = 1, rate: Double = 1_000) {
            samples.withUnsafeBufferPointer { buffer in
                history.append(buffer.baseAddress!, count: buffer.count / stride, stride: stride, rate: rate)
            }
        }
        precondition(history.read().allSatisfy { $0 == AudioPeak() })
        feed([0.125, -0.5])
        feed([.nan, .infinity, -0.1, 0.25])
        precondition(history.read().last == AudioPeak(low: -0.5, high: 0.25))
        feed([-1.2, 2, 0, 0, 0, 0])
        precondition(history.read().last == AudioPeak(low: -1, high: 1))
        feed(Array(repeating: [Float(0.5), Float(-1)], count: 6).flatMap { $0 }, stride: 2)
        precondition(history.read().last == AudioPeak(low: 0, high: 0.5))
        feed(Array(repeating: 0, count: AudioHistory.count * 288), rate: 48_000)
        precondition(history.read().count == AudioHistory.count)
        precondition(history.read().allSatisfy { $0 == AudioPeak() })
        print("OK · live signal, signed peaks, frame boundaries, silence, stride and ring wrap")
    }

    static func checkReadings(_ catalog: Catalog, directory: URL) throws {
        let data = try Data(contentsOf: directory.appendingPathComponent("Jyutping.json"))
        let dictionary = try JSONDecoder().decode([String: String].self, from: data)
        precondition(dictionary.count > 50_000)
        precondition(Romanization.cantonese("銀行，行路。", dictionary: dictionary) == "ngan4 hong4, haang4 lou6.")
        precondition(Romanization.cantonese("你好！", dictionary: dictionary) == "nei5 hou2!")
        precondition(Romanization.reading("Hello!", code: "en") == nil)
        precondition(Romanization.reading("ABC 123", code: "ja") == nil)
        precondition(Romanization.reading("Привет, мир!", code: "ru") == "Privet, mir!")
        precondition(Romanization.reading("你好", code: "zh-Hans") == "nǐ hǎo")
        precondition(Romanization.reading("日本語", code: "ja") == "nihongo")
        precondition(Romanization.reading("カメラ", code: "ja")?.lowercased() == "kamera")
        precondition(Romanization.reading(catalog.vocabulary("ja")["hello"], code: "ja")?.contains("Kyō") == true)
        #if canImport(Darwin)
        let sentence = Romanization.reading("私は東京に行きます。", code: "ja")
        precondition(sentence != nil && !sentence!.contains("東京"))
        #endif
        Romanization.reset()
        print("OK · Russian, tone-marked Pinyin, Jyutping, rōmaji and Latin suppression")
    }
}
