import Foundation
#if canImport(Security)
import Security
#endif
#if os(iOS) && canImport(FoundationModels)
import FoundationModels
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
            guard supports(language.id) else { return "studyUnsupported" }
            if let target, !supports(target) { return "targetUnsupported" }
            return "ready"
        }
        #endif
        return "requires26"
    }

    func reply(to request: TutorRequest, using kind: TutorKind) async throws -> Reply {
        let coach = ConversationCoach(request, catalog: catalog)
        return try await coach.respond { prompt in
            if kind == .qwen { return try await engine.generate(prompt) }
            #if os(iOS) && canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                let target = request.explainIn ?? (request.translateOnly == nil ? nil : request.target)
                let status = Self.localStatus(request.language, target: target)
                if request.explainIn != nil && status == "targetUnsupported" { throw TutorIssue.helpUnavailable }
                guard status == "ready" else { throw TutorIssue.configure }
                return try await onDevice(prompt)
            }
            #endif
            throw TutorIssue.configure
        }
    }
}

#if os(iOS) && canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct GuidedLine {
    @Guide(description: "A brief in-character response to the partner's last words, in the study language. Answer any question directly. No farewell or evaluation.")
    var response: String
    @Guide(description: "One specific new question in the study language. Follow the current learning goal. Finish with a question mark.")
    var question: String
}

@available(iOS 26.0, *)
@Generable
private struct ExpressionHelp {
    @Guide(description: "Only the natural expression in the study language.")
    var example: String
    @Guide(description: "One brief usage tip in the app language.")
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
    func onDevice(_ prompt: TutorPrompt) async throws -> String {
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
        case .dialogue, .translation:
            // Natural language turns never have to satisfy a grading schema.
            var input = prompt.input
            if !prompt.history.isEmpty {
                let prior = prompt.history.map { ($0.role == "user" ? "Partner: " : "You: ") + $0.text }
                input = prior.joined(separator: "\n") + "\nPartner (latest): " + prompt.input
            }
            if prompt.guided {
                let turn = try await session.respond(to: input, generating: GuidedLine.self).content
                return turn.response.trimmingCharacters(in: .whitespacesAndNewlines) + " " + turn.question
            }
            let options = GenerationOptions(sampling: nil, temperature: Double(prompt.temperature),
                                            maximumResponseTokens: prompt.maxTokens)
            return try await session.respond(to: input, options: options).content
        }
    }
}
#endif
