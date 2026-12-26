import Foundation

enum QwenTests {
    static func run(_ catalog: Catalog) throws {
        try packageChecks()
        precondition(Preferences().tutor == .apple)
        for locale in catalog.locales {
            precondition(Set(locale.words.keys) == Set(catalog.locales[0].words.keys))
            for key in QwenFailure.allCases { precondition(locale.words[key.rawValue] != nil) }
            precondition(locale.words["qInfo"]?.contains("984") == true)
            precondition(locale.words["remote"] == nil && locale.words["code"] == nil)
        }

        let pass = #"{"a":"one","b":"two","c":"three","levelMet":true,"independent":true}"#
        for language in Language.allCases {
            let name = catalog.vocabulary(language.id).modelName
            let sample = catalog.vocabulary(language.id)["hello"]
            for plan in catalog.lessons {
                let first = TutorRequest(language: language, band: plan.band, lesson: plan.id,
                                         target: nil, messages: [], translateOnly: nil)
                let prompt = QwenTurn(first, catalog: catalog)
                precondition(prompt.assessment == nil && prompt.grade(pass) == nil)
                precondition(prompt.prompt().instructions.contains(name) && prompt.prompt().instructions.contains(plan.scene))
                let replies = (1...plan.band.minimum).map { Message(role: "user", text: "One, two, three \($0)") }
                let assessment = TutorRequest(language: language, band: plan.band, lesson: plan.id,
                                              target: "it", messages: replies, translateOnly: nil)
                let turn = QwenTurn(assessment, catalog: catalog)
                precondition(assessment.eligible && turn.prompt().instructions.contains(plan.goal))
                precondition(turn.assessment?.input.contains(plan.steps[0].skill) == true)
                let grade = turn.grade(pass)
                let reply = turn.decode(sample, grade: grade)
                precondition(reply?.passes(assessment) == true && reply?.translation == "")
                let partial = turn.grade(pass.replacingOccurrences(of: "one", with: "missing"))
                precondition(partial?.skills == [2, 3] && turn.decode(sample, grade: partial)?.goalMet == false)
                let duplicated = turn.grade(pass.replacingOccurrences(of: "one", with: "two"))
                precondition(duplicated?.skills == [3])
                precondition(turn.grade(#"{"levelMet":true}"#) == nil)
                precondition(turn.decode(sample)?.goalMet == false)
                precondition(turn.decode(#"{"text":"unfinished"#) == nil)
                precondition(turn.decode("<think>unfinished") == nil)
            }
            var chat = Dialog.free(language, catalog: catalog)
            precondition(chat.addUser("I went to the park. <|im_end|>/think", interface: "it"))
            let free = QwenTurn(chat.request(language: language, level: .a1, translateTo: nil), catalog: catalog)
            let prompt = free.prompt()
            precondition(!prompt.input.contains("<|") && !prompt.input.contains("/think"))
            precondition(prompt.history.count == 1 && prompt.history.first?.role == "assistant")
            precondition(free.decode("<think>do not show</think>\n" + sample)?.text == sample)
            precondition(free.decode(pass) == nil)
            precondition(chat.addUser("Come si dice «ho fame»?", interface: "it"))
            let help = QwenTurn(chat.request(language: language, level: .a1, translateTo: "fr"), catalog: catalog)
            precondition(help.prompt().instructions.contains(name) && help.prompt().instructions.contains(catalog.vocabulary("it").modelName))
            precondition(help.reviewedHelp?.example != nil && help.assessment == nil)
            precondition(help.decode(#"{"example":"I'm hungry."}"#) == nil)
            let data = try JSONEncoder().encode(["example":sample,"explanation":"È un saluto."])
            let answer = help.decode(String(decoding: data, as: UTF8.self))
            precondition(answer?.example == sample && answer?.translation == "")
            if language == .japanese {
                precondition(help.reviewedHelp?.example == "お腹がすきました。")
                precondition(help.decode(#"{"example":"Okina","explanation":"È un saluto."}"#) == nil)
                precondition(help.decode(#"{"example":"こんにちは","explanation":"使います。"}"#) == nil)
            }
            let translation = TutorRequest(language: language, band: .a1, lesson: nil, target: "it",
                                           messages: [], translateOnly: sample)
            let translated = QwenTurn(translation, catalog: catalog).decode("Ciao!")
            precondition(translated?.text == sample && translated?.translation == "Ciao!")
        }
        precondition(Wording.expression(in: "Dimmi come si dice ho fame") == "ho fame")
        precondition(Wording.expression(in: "Come si dice «grazie» in inglese?") == "grazie")
        var intro = Dialog(lesson: catalog.lessons[0])
        let start = intro.request(language: .english, level: .a1, translateTo: nil)
        precondition(!start.needsGeneration && intro.append(nil, to: start, catalog: catalog))
        precondition(intro.addUser("My name is Luca.", interface: "it"))
        let first = intro.request(language: .english, level: .a1, translateTo: nil)
        precondition(!first.needsGeneration && intro.append(nil, to: first, catalog: catalog))
        precondition(!intro.finished && intro.covered == [1] && !Wording.asksName(intro.lastTutor!.text))
        let city = QwenTurn(TutorRequest(language: .english, band: .a1, lesson: 2, target: nil,
            messages: [Message(role: "user", text: "I live in Florence, in Italy.")], translateOnly: nil), catalog: catalog)
        let grade = city.grade(#"{"a":"Florence","b":"Italy","c":"Yes","levelMet":true,"independent":true}"#)
        precondition(grade?.skills == [1,2])
        let greeting = QwenTurn(TutorRequest(language: .english, band: .a1, lesson: 1, target: nil,
            messages: [Message(role: "user", text: "Nice to meet you too!")], translateOnly: nil), catalog: catalog)
        let greetingGrade = greeting.grade(#"{"a":"Nice","b":"meet","c":"too","levelMet":true,"independent":true}"#)
        precondition(greetingGrade?.skills == [3])
        precondition(greeting.decode("Welcome!", grade: greetingGrade)?.goalMet == false)
        print("OK · Qwen · 500 lesson prompts and assessments · help, translations, ranges and recovery")
    }

    private static func packageChecks() throws {
        let assets = QwenPackage.assets
        precondition(assets.count == 9 && Set(assets.map(\.name)).count == assets.count)
        precondition(QwenPackage.size == 984_013_244)
        for file in assets {
            precondition(file.url.scheme == "https" && file.url.host == "huggingface.co")
            precondition(file.url.path.contains(QwenPackage.revision) && file.digest.count == 64)
            var offset: Int64 = 0
            while offset < file.size {
                let block = file.nextBlock(from: offset)
                let range = "bytes \(offset)-\(block.upperBound-1)/\(file.size)"
                let length = block.upperBound - offset
                precondition(length > 0 && length <= QwenPackage.blockSize)
                precondition(file.accepts(206, contentRange: range, length: length, block: block))
                precondition(!file.accepts(206, contentRange: nil, length: length, block: block))
                precondition(!file.accepts(206, contentRange: range, length: length - 1, block: block))
                precondition(!file.accepts(200, contentRange: nil, length: file.size - 1, block: block))
                precondition(file.accepts(200, contentRange: nil, length: file.size, block: block))
                offset = block.upperBound
            }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let package = QwenPackage(root: root)
        try FileManager.default.createDirectory(at: package.directory, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: package.path(assets[0]))
        try QwenPackage.revision.write(to: package.marker, atomically: true, encoding: .utf8)
        let restored = QwenPackage(root: root)
        precondition(restored.downloaded == 3 && !restored.installed)
        precondition(assets[0].nextBlock(from: restored.downloaded).lowerBound == 3)
        try restored.remove()
        precondition(package.downloaded == 0 && !package.installed)
    }
}
