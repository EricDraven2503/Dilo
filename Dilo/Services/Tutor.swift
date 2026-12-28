import Foundation
#if canImport(Security)
import Security
#endif
#if os(iOS) && canImport(FoundationModels)
import FoundationModels
#endif
#if os(iOS) && canImport(Translation)
import Translation
#endif

enum TutorIssue: String, Error {
    case configure, unavailable, permissions, silence, speech, storage, limit, helpUnavailable
    case qMissing, qUnsupported, qMemory, replyInterrupted, translationFailed

    static func issue(for error: Error) -> TutorIssue {
        if let issue = error as? TutorIssue { return issue }
        switch error as? QwenFailure {
        case .missing: return .qMissing
        case .unsupported: return .qUnsupported
        case .memory: return .qMemory
        default: return .unavailable
        }
    }
}

struct Tutor: Sendable {
    let catalog: Catalog
    let engine: QwenEngine

    // Remove the obsolete device-only pairing code when upgrading from Library-v1.
    static func retirePairing() {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "Dilo",
            kSecAttrAccount as String: "tutor.access"
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }

    static func localStatus(_ language: Language, target: String?) -> String {
        modelStatus(language.id, target: target)
    }

    private static func modelStatus(_ code: String, target: String?) -> String {
        #if os(iOS) && canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let model = SystemLanguageModel.default
            switch model.availability {
            case .available: break
            case .unavailable(.deviceNotEligible): return "device"
            case .unavailable(.appleIntelligenceNotEnabled): return "disabled"
            case .unavailable(.modelNotReady): return "preparing"
            default: return "unavailable"
            }
            func supports(_ code: String) -> Bool {
                if code == "yue" {
                    return model.supportedLanguages.contains { $0.languageCode?.identifier == "yue" }
                }
                return model.supportsLocale(Locale(identifier: code))
            }
            guard supports(code) else { return "studyUnsupported" }
            if let target, !supports(target) { return "targetUnsupported" }
            return "ready"
        }
        #endif
        return "requires26"
    }

    func reply(to request: TutorRequest, using selection: TutorKind) async throws -> Reply {
        let target = request.explainIn ?? (request.translateOnly == nil ? nil : request.target)
        let kind = selection == .automatic
            ? selection.resolved(appleReady: Self.localStatus(request.language, target: target) == "ready")
            : selection
        if selection == .automatic && kind == .apple && request.translateOnly == nil { await engine.unload() }
        try Task.checkCancellation()
        let coach = ConversationCoach(request, catalog: catalog, tutor: kind)
        let installed = await Self.installedExample(for: coach)
        return try await coach.respond(installedExample: installed) { prompt in
            #if os(iOS) && canImport(FoundationModels)
            // A separated note only contains the original expression, so Apple
            // only needs to support the interface language for this step.
            if #available(iOS 26.0, *), selection == .automatic, prompt.kind == .usage,
               let code = request.explainIn, Self.modelStatus(code, target: nil) == "ready" {
                return try await onDevice(prompt)
            }
            #endif
            if kind == .qwen { return try await engine.generate(prompt) }
            #if os(iOS) && canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                let status = Self.localStatus(request.language, target: target)
                if request.explainIn != nil && status == "targetUnsupported" { throw TutorIssue.helpUnavailable }
                guard status == "ready" else { throw TutorIssue.configure }
                return try await onDevice(prompt)
            }
            #endif
            throw TutorIssue.configure
        }
    }

    // A direct session can only use languages already on the phone. Asking for
    // help never opens a download prompt or enables automatic translation.
    private static func installedExample(for coach: ConversationCoach) async -> String? {
        #if os(iOS) && canImport(Translation)
        if #available(iOS 26.0, *), let help = coach.help, coach.reviewedHelp == nil,
           help.sourceCode != "und", help.sourceCode != help.study.id, !Task.isCancelled {
            let from = Locale.Language(identifier: help.sourceCode)
            let to = Locale.Language(identifier: help.study.id)
            let availability = LanguageAvailability()
            if help.sourceCode == "yue" || help.study == .cantonese {
                let languages = await availability.supportedLanguages
                guard languages.contains(where: { $0.languageCode?.identifier == "yue" }) else { return nil }
            }
            guard case .installed = await availability.status(from: from, to: to), !Task.isCancelled else { return nil }
            let session = TranslationSession(installedSource: from, target: to)
            let result = try? await session.translate(help.source)
            return result?.targetText
        }
        #endif
        return nil
    }
}

#if os(iOS) && canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct ExpressionHelp {
    @Guide(description: "One natural translation in the study language. Write it exactly once, with no label or pronunciation.")
    var example: String
    @Guide(description: "One practical usage tip only in the requested app language. Do not quote or repeat either phrase.")
    var explanation: String
}

@available(iOS 26.0, *)
@Generable
private struct AssessmentFields {
    @Guide(description: "Exact words the student used for skill a, empty if absent.")
    var a: String
    @Guide(description: "Exact words the student used for skill b, empty if absent.")
    var b: String
    @Guide(description: "Exact words the student used for skill c, empty if absent.")
    var c: String
    @Guide(description: "Does the whole exchange meet the CEFR standard?")
    var levelMet: Bool
    @Guide(description: "Does the student contribute relevant original language?")
    var independent: Bool
    @Guide(description: "A brief, specific strength or suggestion in the study language.")
    var feedback: String
}

@available(iOS 26.0, *)
private extension Tutor {
    // Rebuild from the visible chat. A cancelled generation, rejected draft
    // or side explanation must never become part of the model's memory.
    func continueDialogue(_ prompt: TutorPrompt) async throws -> String {
        let dialogue = prompt.appleDialogue
        func text(_ value: String) -> Transcript.Segment {
            .text(Transcript.TextSegment(content: value))
        }
        var entries: [Transcript.Entry] = [
            .instructions(.init(segments: [text(prompt.instructions)], toolDefinitions: []))
        ]
        for turn in dialogue.past {
            entries.append(.prompt(.init(segments: [text(turn.prompt)])))
            entries.append(.response(.init(assetIDs: [], segments: [text(turn.response)])))
        }
        let session = LanguageModelSession(transcript: Transcript(entries: entries))
        let options = GenerationOptions(sampling: nil, temperature: Double(prompt.temperature),
                                        maximumResponseTokens: prompt.maxTokens)
        return try await session.respond(to: dialogue.input, options: options).content
    }

    func onDevice(_ prompt: TutorPrompt) async throws -> String {
        if prompt.kind == .dialogue && !prompt.history.isEmpty {
            return try await continueDialogue(prompt)
        }
        let session = LanguageModelSession(instructions: prompt.instructions)
        switch prompt.kind {
        case .review:
            let r = try await session.respond(to: prompt.input, generating: AssessmentFields.self).content
            let fields = ReviewPage.Assessment(a: r.a, b: r.b, c: r.c, levelMet: r.levelMet,
                                               independent: r.independent, feedback: r.feedback)
            return String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
        case .help:
            let r = try await session.respond(to: prompt.input, generating: ExpressionHelp.self).content
            return String(decoding: try JSONEncoder().encode(["example": r.example, "explanation": r.explanation]), as: UTF8.self)
        case .dialogue, .translation, .usage:
            // Natural language turns never have to satisfy a grading schema.
            var input = prompt.input
            if !prompt.history.isEmpty {
                let prior = prompt.history.map { ($0.role == "user" ? "Partner: " : "You: ") + $0.text }
                input = prior.joined(separator: "\n") + "\nPartner (latest): " + prompt.input
            }
            // A question can stand on its own. ConversationCoach checks the
            // actual turn and repairs a missing question for both providers.
            let options = GenerationOptions(sampling: nil, temperature: Double(prompt.temperature),
                                            maximumResponseTokens: prompt.maxTokens)
            return try await session.respond(to: input, options: options).content
        }
    }
}
#endif
