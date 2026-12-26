import Foundation

enum ConversationTests {
    static func reply(_ text: String, _ evidence: [Int] = [], focus: Int = 0, pass: Bool = false) -> Reply {
        Reply(text: text, translation: "Original translation", goalMet: pass, levelMet: pass,
              independent: pass, evidence: evidence, focus: focus)
    }

    static func run(_ catalog: Catalog) throws {
        precondition(Band.allCases.map(\.minimum) == [1, 2, 3, 4, 5])
        precondition(Set(catalog.lessons.map(\.scene)).count == 100)
        try introduction(catalog)
        try longConversation(catalog)
        for lang in Language.allCases {
            for lesson in catalog.lessons {
                let opener = "Opening \(lesson.id)?"
                for index in 1...3 {
                    // Supply a different pair of covered skills; a repeated prompt must target the missing one.
                    let previous = [1,2,3].filter { $0 != index }
                    let r = TutorRequest(language: lang, band: lesson.band, lesson: lesson.id, target: "it",
                        messages: [Message(role: "assistant", text: opener), Message(role: "user", text: "Example")],
                        translateOnly: nil, covered: previous, stalls: 1, lastFocus: previous[0])
                    let prompt = r.instructions(in: catalog)
                    precondition(prompt.contains(lesson.scene) && prompt.contains(lesson.steps[index-1].skill))
                    precondition(prompt.contains("DONE") && prompt.contains("Switch tactics"))
                    let repair = r.resolve(reply("Hi. \(opener)"), catalog: catalog)
                    precondition(repair != nil && repair?.focus == index, "lesson \(lesson.id), focus \(index)")
                    precondition(repair?.translation != "Original translation" && repair?.translation.isEmpty == false)
                    precondition(repair?.text == catalog.cues[lesson.steps[index-1].cue]?[lang.id])
                    precondition(repair?.passes(r) == false && repair?.evidence == previous)
                }
            }
        }
        let free = Dialog.free(.english, catalog: catalog)
        var conversation = free
        conversation.lines.append(Line(user: true, text: "It was fine."))
        let input = conversation.request(language: .english, level: .b2, translateTo: nil)
        precondition(conversation.append(reply(free.lastTutor!.text, [1,2,3], pass: true), to: input, catalog: catalog))
        precondition(!conversation.finished && conversation.covered.isEmpty && conversation.lastTutor?.text != free.lastTutor?.text)
        let translation = TutorRequest(language: .english, band: .a1, lesson: nil, target: "it",
                                       messages: [], translateOnly: "How was your day?")
        precondition(translation.resolve(reply("Translated"), catalog: catalog) == nil)
        print("OK · 1,500 targeted repairs · 5 languages · introductions, long context, free chat and translation")
    }

    static func introduction(_ catalog: Catalog) throws {
        var d = Dialog(lesson: catalog.lesson(1))
        func turn(_ learner: String?, _ proposal: Reply) -> String {
            if let learner { d.lines.append(Line(user: true, text: learner)) }
            let r = d.request(language: .english, level: .c1, translateTo: "it")
            let old = d.lines.filter { !$0.user }.map(\.text)
            precondition(r.needsGeneration == (learner != nil && learner != "My name is Luca." && !r.repeated))
            precondition(d.append(r.needsGeneration ? proposal : nil, to: r, catalog: catalog))
            let line = d.lastTutor!
            precondition(!old.contains(line.text))
            return line.text
        }
        let spam = reply("Hello, I am Hannah. What is your name?", focus: 1)
        precondition(turn(nil, spam) == catalog.cues["open"]?["en"])
        let answer = turn("My name is Luca.", reply("Hi! I'm Paul, what’s your name?", [1,2,3], focus: 1, pass: true))
        precondition(answer == catalog.cues["askName"]?["en"] && d.covered == [1] && !d.finished)
        precondition(d.lastTutor?.translations["it"] == catalog.cues["askName"]?["it"])
        for s in ["My name is Luca", "MY NAME IS LUCA!"] {
            precondition(!d.needsNewAnswer(s))
            let answer = turn(s, spam)
            precondition(!answer.lowercased().contains("your name"))
            precondition(!d.finished && d.covered == [1])
        }
        precondition(d.needsNewAnswer("My name is Luca!") && !d.needsNewAnswer("And you?"))
        precondition(!Dialog.free(.english, catalog: catalog).needsNewAnswer("My name is Luca!"))
        let response = turn("And you?", reply("What can I call you?", [2]))
        precondition(response.contains("Sam") && d.covered == [1,2] && !d.finished)
        let closing = turn("Nice to meet you!", reply("What is your name?", [3], focus: 1, pass: true))
        precondition(d.finished && !closing.contains("?") && d.covered == [1,2,3])
        precondition(Dialog(lesson: catalog.lesson(1)).covered.isEmpty)
        let full = TutorRequest(language: .english, band: .a1, lesson: 1, target: "fr",
                                messages: [Message(role:"assistant",text:"Hi!"), Message(role:"user",text:"Hi, I'm Alex. And you?")],
                                translateOnly:nil)
        let complete = full.resolve(reply("More?", [1,2,3], pass: true), catalog: catalog)!
        precondition(complete.passes(full) && complete.text.contains("Sam") && complete.translation.isEmpty)
        let incomplete = full.resolve(reply("Try once more.", [1,2,3]), catalog: catalog)!
        precondition(!incomplete.passes(full))
        let legacy = try JSONDecoder().decode(Reply.self, from: Data(#"{"text":"Hi!","translation":"","goalMet":false,"levelMet":false,"independent":false}"#.utf8))
        precondition(legacy.evidence == nil && !legacy.passes(full))
        let pairs: [(Language, String)] = [(.english,"My name is Luca."), (.russian,"Меня зовут Саша."),
            (.mandarin,"我叫小明。"), (.cantonese,"我叫阿明。"), (.japanese,"私はゆきです。")]
        for (lang, text) in pairs {
            let r = TutorRequest(language: lang, band: .a1, lesson:1, target:nil,
                messages:[Message(role:"assistant",text:catalog.cues["open"]![lang.id]!), Message(role:"user",text:text)],
                translateOnly:nil)
            precondition(r.known == [1])
            precondition(r.resolve(spam, catalog:catalog)?.text == catalog.cues["askName"]?[lang.id])
        }
    }

    static func longConversation(_ catalog: Catalog) throws {
        var d = Dialog(lesson: catalog.lesson(100))
        let first = d.request(language: .english, level: .a1, translateTo: nil)
        d.append(reply("What did I leave unsaid?"), to: first, catalog: catalog)
        for n in 1...46 {
            d.lines.append(Line(user: true, text: "My point \(n) is about our shared plan."))
            let r = d.request(language: .english, level: .a1, translateTo: nil)
            precondition(r.messages.count <= 16 && r.band == .c1)
            let ids = n == 1 ? [1] : n == 25 ? [2] : n == 46 ? [3] : []
            precondition(d.append(reply("New detail \(n).", ids, pass: n == 46), to:r, catalog:catalog))
            precondition(d.lines.count <= 80 && d.covered.contains(1) && d.finished == (n == 46))
        }
        precondition(d.covered == [1,2,3])
        var long = Dialog(lesson: catalog.lesson(61))
        let text = String(repeating:"I can agree to that. ", count:20) + "My final offer is Friday."
        long.lines.append(Line(user:true,text:text))
        let r = long.request(language:.english,level:.a1,translateTo:nil)
        let json = try r.localInput()
        precondition(json.contains("My final offer is Friday.") && !r.eligible)
        let same = TutorRequest(language:.english,band:.a2,lesson:21,target:nil,messages:[
            Message(role:"assistant",text:"Hi Mia. What did you do on Sunday?"),
            Message(role:"user",text:"I went cycling.")], translateOnly:nil)
        let newLine = same.resolve(reply("Hi Alex! What did you do on Sunday?",[1]),catalog:catalog)
        precondition(newLine?.focus == 2 && newLine?.text != nil)
        let paraphrase = same.resolve(reply("How did you spend your weekend?",[1],focus:1),catalog:catalog)
        precondition(paraphrase?.focus == 2)
        let echo = TutorRequest(language:.english,band:.a1,lesson:2,target:nil,messages:[
            Message(role:"assistant",text:"Where are you from?"),Message(role:"user",text:"Where are you from!")],translateOnly:nil)
        precondition(!echo.eligible)
    }
}
