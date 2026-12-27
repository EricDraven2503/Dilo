import SwiftUI
import Translation

/// A session belongs to one visible Room and one batch. Never retain it across
/// view updates or send it to a background translation task.
struct SystemTranslation: View {
    let model: StudyModel
    let batch: TranslationBatch
    @State private var configuration: TranslationSession.Configuration?
    @State private var needsDownload = false

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                let source = Locale.Language(identifier: batch.language.id)
                let target = Locale.Language(identifier: batch.target)
                let availability = LanguageAvailability()
                // Do not silently interpret a Cantonese request as Mandarin.
                if batch.language == .cantonese || batch.target == "yue" {
                    let languages = await availability.supportedLanguages
                    if !languages.contains(where: { $0.languageCode?.identifier == "yue" }) {
                        if !Task.isCancelled { model.finishSystemTranslation(batch) }
                        return
                    }
                }
                let status = await availability.status(from: source, to: target)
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
                    do {
                        let response = try await session.translate(item.source)
                        guard !Task.isCancelled, model.current(batch) else { return }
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
