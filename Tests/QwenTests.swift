import Foundation

enum QwenTests {
    static func run(_ catalog: Catalog) throws {
        try packageChecks()
        precondition(Preferences().tutor == .apple)
        precondition(catalog.vocabulary("it").objectives?.flatMap { $0 }.count == 300)
        precondition(catalog.vocabulary("en").objectives?.flatMap { $0 }.count == 300)
        for locale in catalog.locales {
            precondition(Set(locale.words.keys) == Set(catalog.locales[0].words.keys))
            for key in QwenFailure.allCases { precondition(locale.words[key.rawValue] != nil) }
            precondition(locale.words["qInfo"]?.contains("984") == true)
            precondition(locale.words["remote"] == nil && locale.words["code"] == nil)
        }

        for language in Language.allCases {
            let sample = catalog.vocabulary(language.id)["hello"]
            precondition(ConversationCoach.readable(sample, in: language.id))
            for plan in catalog.lessons {
                let d = Dialog(lesson: plan)
                let input = d.request(language: language, level: .a1, translateTo: "it")
                let open = ConversationCoach(input, catalog: catalog).prompt()
                precondition(open.kind == .dialogue && !open.instructions.contains("JSON"))
                precondition(plan.id == 1 || open.instructions.contains(plan.scene))
                precondition(open.history.isEmpty && open.input == "Begin the scene now.")
                precondition(plan.developments.count == 2 && Set(plan.developments).count == 2)
                for index in 0..<2 {
                    let count = index == 0 ? plan.band.minimum / 2 : plan.band.minimum - 1
                    let messages = (1...count).map { Message(role: "user", text: "answer \($0)") }
                    let r = TutorRequest(language: language, band: plan.band, lesson: plan.id, target: nil,
                                         messages: messages, translateOnly: nil)
                    let coach = ConversationCoach(r, catalog: catalog)
                    let dialogue = coach.prompt()
                    precondition(dialogue.instructions.contains(plan.developments[index]))
                    let grade = coach.assessmentPrompt(ReviewPage.split(messages)[0], lesson: plan)
                    precondition(grade.kind == .review && grade.input.contains(plan.steps[index].skill))
                }
            }
            let t = TutorRequest(language: language, band: .a1, lesson: nil, target: "it",
                                 messages: [], translateOnly: sample)
            let translate = ConversationCoach(t, catalog: catalog).prompt()
            precondition(translate.kind == .translation && translate.input == sample)
            precondition(translate.instructions.contains("italiano"))
            var d = Dialog.free()
            d.addUser("Dimmi come si dice ho fame", interface: "it")
            let request = d.request(language: language, level: .a1, translateTo: nil)
            let coach = ConversationCoach(request, catalog: catalog)
            precondition(coach.prompt().kind == .help)
            precondition(ConversationCoach.readable(coach.reviewedHelp!.example!, in: language.id))
        }
        precondition(!ConversationCoach.readable("Zao shang hao", in: "zh-Hans"))
        precondition(!ConversationCoach.readable("簡単です", in: "ru"))
        print("OK · 500 scenes, 1000 developments, Qwen package, locales, translation and help")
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
