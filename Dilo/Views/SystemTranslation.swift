import SwiftUI
import Translation

/// A session belongs to one visible screen and one batch. Never retain it across
/// view updates or send it to a background translation task.
struct SystemTranslation: View {
    let model: StudyModel
    let batch: TranslationBatch
    @State private var configuration: TranslationSession.Configuration?
    @State private var needsDownload = false
    @State private var viaEnglish = false

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                var source = Locale.Language(identifier: batch.language.id)
                let target = Locale.Language(identifier: batch.target)
                let availability = LanguageAvailability()
                var supported = true
                // Do not silently interpret a Cantonese request as Mandarin.
                if batch.language == .cantonese || batch.target == "yue" {
                    let languages = await availability.supportedLanguages
                    supported = languages.contains(where: { $0.languageCode?.identifier == "yue" })
                }
                var status: LanguageAvailability.Status = .unsupported
                if supported { status = await availability.status(from: source, to: target) }
                // The second leg can use an already installed system pair. Do
                // not request extra downloads just for this indirect route.
                if case .unsupported = status, batch.canBridge, batch.target != "yue" {
                    source = Locale.Language(identifier: "en")
                    if case .installed = await availability.status(from: source, to: target) {
                        status = .installed
                        viaEnglish = true
                    }
                }
                guard !Task.isCancelled, model.current(batch) else { return }
                switch status {
                case .installed: break
                case .supported:
                    guard model.canRequestDownload(batch) else {
                        model.finishSystemTranslation(batch)
                        return
                    }
                    needsDownload = true
                default:
                    model.finishSystemTranslation(batch)
                    return
                }
                configuration = TranslationSession.Configuration(source: source, target: target)
            }
            .translationTask(configuration) { session in
                if needsDownload {
                    do { try await session.prepareTranslation() }
                    catch {
                        guard !Task.isCancelled else { return }
                        model.finishSystemTranslation(batch, downloadUnavailable: true)
                        return
                    }
                }
                for item in batch.items {
                    guard !Task.isCancelled, model.current(batch) else { return }
                    guard model.missing(item, in: batch) else { continue }
                    do {
                        var input = item.source
                        if viaEnglish {
                            guard let english = try await model.englishBridge(item, batch: batch) else { continue }
                            input = english
                        }
                        guard !Task.isCancelled, model.current(batch) else { return }
                        let response = try await session.translate(input)
                        guard !Task.isCancelled, model.current(batch) else { return }
                        if viaEnglish && Wording.key(response.targetText) == Wording.key(input) { continue }
                        model.receiveTranslation(response.targetText, for: item, batch: batch)
                    } catch {
                        if Task.isCancelled { return }
                        // A single bad line does not invalidate the other results.
                    }
                }
                model.finishSystemTranslation(batch)
            }
    }
}
