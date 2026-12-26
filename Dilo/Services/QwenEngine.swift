import Foundation
#if os(iOS) && !targetEnvironment(simulator)
import os
import Metal
import MLX
import MLXLLM
import MLXLMCommon
#endif

/// Dilo shares the weights, never the session, between languages or exercises.
/// Serialize loading, generation and release, including across actor suspension.
actor QwenEngine {
    let package: QwenPackage
    private var locked = false
    private var waiting = [CheckedContinuation<Void, Never>]()
    #if os(iOS) && !targetEnvironment(simulator)
    private var model: ModelContainer?
    #endif

    init(package: QwenPackage) { self.package = package }

    static var supported: Bool {
        #if os(iOS) && !targetEnvironment(simulator)
        return MTLCreateSystemDefaultDevice() != nil
        #else
        return false
        #endif
    }

    private func acquire() async {
        if !locked { locked = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func release() {
        if waiting.isEmpty { locked = false }
        else { waiting.removeFirst().resume() }
    }

    func unload() async {
        await acquire()
        defer { release() }
        #if os(iOS) && !targetEnvironment(simulator)
        if model != nil {
            model = nil
            MLX.Memory.clearCache()
        }
        #endif
    }

    func reply(_ turn: QwenTurn) async throws -> Reply {
        #if os(iOS) && !targetEnvironment(simulator)
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        guard Self.supported else { throw QwenFailure.unsupported }
        guard package.installed else { throw QwenFailure.missing }
        if model == nil {
            // Leave room for the tokenizer, the prompt and the live audio pipeline.
            let free = os_proc_available_memory()
            guard free == 0 || free > UInt64(QwenPackage.size) + 384 * 1024 * 1024 else {
                throw QwenFailure.memory
            }
            MLX.Memory.cacheLimit = 48 * 1024 * 1024
            let config = ModelConfiguration(directory: package.directory, extraEOSTokens: ["<|im_end|>"])
            model = try await LLMModelFactory.shared.loadContainer(configuration: config)
        }
        guard let model else { throw TutorIssue.unavailable }
        func generate(_ prompt: QwenTurn.Prompt, retry: Bool) async throws -> String {
            try Task.checkCancellation()
            let parameters = GenerateParameters(maxTokens: prompt.maxTokens,
                                                temperature: retry ? 0.35 : prompt.temperature,
                                                topP: 0.8, topK: 20, prefillStepSize: 128)
            let reminder = retry ? "\nBe concise. Follow the requested language and format exactly." : ""
            let messages: [Chat.Message] = prompt.history.map {
                $0.role == "assistant" ? .assistant($0.text) : .user($0.text)
            }
            let chat = ChatSession(model, instructions: prompt.instructions + reminder, history: messages,
                                   generateParameters: parameters, additionalContext: ["enable_thinking": false])
            let output = try await chat.respond(to: prompt.input)
            try Task.checkCancellation()
            return output
        }

        var grade: QwenTurn.Grade?
        if let assessment = turn.assessment {
            grade = turn.grade(try await generate(assessment, retry: false))
        }
        let prompt = turn.prompt(after: grade)
        for attempt in 0..<2 {
            let output = try await generate(prompt, retry: attempt > 0)
            if let reply = turn.decode(output, grade: grade) { return reply }
        }
        throw TutorIssue.unavailable
        #else
        throw QwenFailure.unsupported
        #endif
    }
}
