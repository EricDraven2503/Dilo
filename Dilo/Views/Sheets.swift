import SwiftUI
import UIKit

struct LanguagePicker: View {
    @ObservedObject var model: StudyModel
    var body: some View {
        VStack(spacing: 0) {
            PanelBar(title: model.words["learn"], close: model.words["close"]) { Color.clear.frame(height: 1) }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Language.allCases) { language in
                        Button { model.switchLanguage(language) } label: {
                            HStack(spacing: 14) {
                                Text(language.flag).font(.title2)
                                Text(model.words.name(of: language)).fontWeight(.medium)
                                Spacer()
                                if model.language == language { Image(systemName: "checkmark.circle.fill") }
                            }.padding(.horizontal, 18).frame(minHeight: 54)
                                .background(language == model.language ? Color.surface : .clear,
                                            in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
                        }.buttonStyle(Press()).accessibilityAddTraits(language == model.language ? .isSelected : [])
                    }
                }.padding(.horizontal, 18)
            }
        }
    }
}

/// A library tab must not scale down, fade or move while the finger is down.
private struct LibraryTabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct LibraryView: View {
    @ObservedObject var model: StudyModel
    @State private var showingCourse: Bool
    @State private var pending: Lesson?
    private var w: Vocabulary { model.words }
    init(model: StudyModel, startOnCourse: Bool) {
        self.model = model
        _showingCourse = State(initialValue: startOnCourse || model.lastLibraryTabWasCourse)
    }
    var body: some View {
        VStack(spacing: 12) {
            PanelBar(title: "\(model.language.flag)  \(w.name(of: model.language))", close: w["close"]) {
                Badge(band: model.book.level)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                tab(w["course"], on: true)
                tab(w["savedList"], on: false)
            }.padding(4).background(Color.surface, in: RoundedRectangle(cornerRadius: 23)).padding(.horizontal, 18)
                .fixedSize(horizontal: false, vertical: true)
            // Both scroll containers retain their size, identity and content offset.
            ZStack(alignment: .top) {
                course
                    .opacity(showingCourse ? 1 : 0)
                    .allowsHitTesting(showingCourse).accessibilityHidden(!showingCourse)
                phrases
                    .opacity(showingCourse ? 0 : 1)
                    .allowsHitTesting(!showingCourse).accessibilityHidden(showingCourse)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.large])
        .presentationContentInteraction(.scrolls)
        .alert(w["warn"], isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { lesson in
            Button(w["continue"]) { model.start(lesson) }
            Button(w["no"], role: .cancel) { pending = nil }
        }
    }
    private func tab(_ title: String, on: Bool) -> some View {
        Button {
            guard showingCourse != on else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                showingCourse = on
                model.lastLibraryTabWasCourse = on
            }
        } label: {
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.75)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 47)
                .foregroundStyle(showingCourse == on ? Color.ink : .muted)
                .background(showingCourse == on ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 19))
        }.buttonStyle(LibraryTabStyle()).accessibilityAddTraits(showingCourse == on ? .isSelected : [])
    }
    private var course: some View {
        ScrollViewReader { reader in
            VStack(spacing: 6) {
                HStack {
                    ForEach(Band.allCases) { band in
                        Button { withAnimation(.easeInOut(duration: 0.26)) { reader.scrollTo(band, anchor: .top) } } label: {
                            Badge(band: band, size: 38).frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(Press())
                    }
                }.padding(.horizontal, 18)
                ScrollView {
                    LazyVStack(spacing: 9) {
                        ForEach(Band.allCases) { band in
                            HStack {
                                Text(band.rawValue).font(.title2.bold()).foregroundStyle(band.color)
                                Spacer()
                                Text("\(model.book.count(band)) / 20").font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Color.muted)
                            }.padding(.vertical, 8).id(band)
                            ForEach(model.catalog.lessons.filter { $0.band == band }) { lesson in
                                row(lesson)
                            }
                        }
                    }.padding(.horizontal, 19).padding(.bottom, 25)
                }
                .onAppear {
                    let band = model.dialog.lesson?.band ?? model.book.level
                    if band != .a1 { reader.scrollTo(band, anchor: .top) }
                }
            }
        }
    }
    private func row(_ lesson: Lesson) -> some View {
        let done = model.book.passed.contains(lesson.id)
        let resume = model.canResume(lesson)
        let color: Color = done ? .complete : .incomplete
        return Button {
            if model.book.warns(for: lesson) { pending = lesson } else { model.start(lesson) }
        } label: {
            HStack(spacing: 13) {
                Text(String(format: "%02d", lesson.id)).font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(color).frame(width: 33, height: 33).background(color.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(w.title(lesson)).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    if resume {
                        Label(w["qResume"], systemImage: "play.fill").font(.caption).foregroundStyle(Color.muted)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(color)
            }
            .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 61)
            .background(color.opacity(done ? 0.15 : 0.13), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(color.opacity(0.32)))
        }.buttonStyle(Press()).accessibilityValue(Text(w[done ? "done" : "todo"]))
    }
    private var phrases: some View {
        SavedPhrases(model: model, voice: model.voice, visible: !showingCourse)
    }
}

private struct SavedPhrases: View {
    @ObservedObject var model: StudyModel
    @ObservedObject var voice: Voice
    let visible: Bool
    @State private var revealed: UUID?
    @State private var rowWidth: CGFloat = 0
    private var w: Vocabulary { model.words }

    var body: some View {
        Group {
            if model.book.phrases.isEmpty {
                ContentUnavailableView(w["empty"], systemImage: "bookmark", description: Text(w["hintSave"]))
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.book.phrases) { phrase in
                            SavedPhraseRow(model: model, phrase: phrase, playing: voice.speakingPhraseID == phrase.id,
                                           revealed: $revealed, width: rowWidth)
                                .onAppear { model.phraseVisibility(phrase, visible: true) }
                                .onDisappear { model.phraseVisibility(phrase, visible: false) }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
                    .padding(.horizontal, 18).padding(.bottom, 24)
                }
                .onScrollPhaseChange { _, phase in
                    guard visible else { return }
                    if phase == .interacting, revealed != nil { revealed = nil }
                    model.setPhrasesScrolling(phase != .idle)
                }
            }
        }
        .background {
            if visible, let batch = model.translationBatch, batch.savedPhrases {
                SystemTranslation(model: model, batch: batch).id(batch.id)
            }
        }
        .onChange(of: visible, initial: true) { _, shown in
            revealed = nil
            model.displayPhrases(shown)
        }
        .onDisappear { model.displayPhrases(false) }
    }
}

// A SwiftUI DragGesture can win the scroll before its first onChanged callback.
// Reject vertical pans at recognition time, before either view owns the drag.
private struct PhraseSwipe: UIGestureRecognizerRepresentable {
    let open: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGPoint?) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var open = false

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let delta = pan.translation(in: nil)
            return PhraseSwipeAction.canBegin(delta == .zero ? pan.velocity(in: nil) : delta, open: open)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        context.coordinator.open = open
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.open = open
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: changed(recognizer.translation(in: nil).x)
        case .ended: ended(recognizer.translation(in: nil))
        case .cancelled, .failed: ended(nil)
        default: break
        }
    }
}

private struct SavedPhraseRow: View {
    @ObservedObject var model: StudyModel
    let phrase: Phrase
    let playing: Bool
    @Binding var revealed: UUID?
    let width: CGFloat
    @State private var drag: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var actionWidth: CGFloat = 106
    private var w: Vocabulary { model.words }
    private var open: Bool { revealed == phrase.id }
    private var revealWidth: CGFloat { min(actionWidth, width * 0.55) }
    private var distance: CGFloat { min(width, max(0, (open ? revealWidth : 0) - drag)) }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(phrase.text).foregroundStyle(Color.white).textSelection(.enabled)
                if let reading = Romanization.reading(phrase.text, code: phrase.sourceCode ?? model.language.id) {
                    Text(reading).foregroundStyle(Color.white).textSelection(.enabled)
                }
                translation
                Text(phrase.created, format: .dateTime.day().month(.wide).year().hour().minute()
                    .locale(Locale(identifier: w.id)))
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                if model.phraseAudioFailed == phrase.id {
                    Text(w["speech"]).font(.caption).foregroundStyle(Color.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            RoundButton(symbol: playing ? "stop.fill" : "speaker.wave.2", label: w[playing ? "stop" : "listen"],
                        size: 44, active: playing) {
                revealed = nil
                model.playPhrase(phrase)
            }.accessibilityHint(Text(phrase.text))
        }
        .padding(.vertical, 14).padding(.leading, 16).padding(.trailing, 12)
        .background(Color.surface)
        .contentShape(Rectangle())
        .onTapGesture { if revealed != nil { revealed = nil } }
        .gesture(PhraseSwipe(open: open, changed: { drag = $0 }, ended: finishSwipe))
        .offset(x: -distance)
        .background(alignment: .trailing) {
            if distance > 0 {
                Button(role: .destructive, action: remove) {
                    Text(w["delete"]).font(.body.weight(.semibold)).foregroundStyle(Color.white)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                        .frame(width: max(revealWidth, distance)).frame(maxHeight: .infinity)
                        .background(Color.red).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHidden(!open)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeOut(duration: 0.18), value: open)
        .accessibilityAction(named: Text(w["delete"])) { remove() }
    }

    @ViewBuilder private var translation: some View {
        if model.settings.translating && model.settings.target != model.language.id {
            if let text = model.translation(for: phrase) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text)
                    if let reading = Romanization.reading(text, code: model.settings.target) { Text(reading) }
                }.font(.subheadline).foregroundStyle(Color.muted).textSelection(.enabled)
            } else if model.phraseFailures.contains(phrase.id) {
                Button { model.retryPhrase(phrase.id) } label: {
                    Label(w["retry"], systemImage: "arrow.clockwise").font(.footnote)
                }.buttonStyle(.plain).accessibilityHint(Text(w["translationFailed"]))
            } else {
                ProgressView().controlSize(.small).accessibilityLabel(Text(w["translation"]))
            }
        }
    }

    private func finishSwipe(_ delta: CGPoint?) {
        withAnimation(.easeOut(duration: 0.18)) {
            drag = 0
            switch PhraseSwipeAction.end(delta, open: open, width: width, revealWidth: revealWidth) {
            case .unchanged: break
            case .reveal: revealed = phrase.id
            case .close: revealed = nil
            case .delete: remove()
            }
        }
    }

    private func remove() {
        withAnimation(.easeOut(duration: 0.2)) {
            revealed = nil
            model.deletePhrase(phrase)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: StudyModel
    @State private var tutorEditor = false
    @State private var confirmClear = false
    private var w: Vocabulary { model.words }
    var body: some View {
        VStack(spacing: 0) {
            PanelBar(title: w["settings"], close: w["close"]) { Color.clear.frame(height: 1) }
            List {
                Section {
                    picker(w["interface"], symbol: "globe", selection: $model.library.preferences.interface)
                    picker(w["translation"], symbol: "character.bubble", selection: $model.library.preferences.target)
                }.listRowBackground(Color.surface)
                Section(w["levels"]) {
                    ForEach(Language.allCases) { language in
                        HStack(spacing: 11) {
                            Text(language.flag).font(.title3)
                            Text(w.name(of: language)).lineLimit(2).minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            Text("\(model.library[language].passed.count)/100")
                                .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                            Badge(band: model.library[language].level, size: 36)
                        }.padding(.vertical, 3)
                    }
                }.listRowBackground(Color.surface)
                Section {
                    Button { tutorEditor = true } label: {
                        HStack {
                            Label(w["tutor"], systemImage: "waveform")
                            Spacer()
                            Text(model.tutorLabel)
                                .font(.subheadline).foregroundStyle(Color.muted)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.muted)
                        }
                    }
                    Button { model.clearCache() } label: {
                        HStack {
                            Label(w["cache"], systemImage: "trash")
                            Spacer()
                            if model.feedback == "cleared" { Image(systemName: "checkmark.circle.fill") }
                        }
                    }
                    .accessibilityValue(Text(model.feedback == "cleared" ? w["cleared"] : ""))
                    Button(role: .destructive) { confirmClear = true } label: {
                        Label(w["clearChats"], systemImage: "bubble.left.and.bubble.right")
                    }
                    .confirmationDialog(w["clearChats"], isPresented: $confirmClear, titleVisibility: .visible) {
                        Button(w["delete"], role: .destructive) { model.clearChats() }
                        Button(w["no"], role: .cancel) {}
                    }
                }.listRowBackground(Color.surface)
            }.scrollContentBackground(.hidden).listSectionSpacing(20)
        }.sheet(isPresented: $tutorEditor) {
            TutorEditor(model: model, download: model.qwen).presentationBackground(Color.ink)
        }
    }
    private func picker(_ title: String, symbol: String, selection: Binding<String>) -> some View {
        Picker(selection: selection) {
            ForEach(model.catalog.locales) { locale in Text(locale.name).tag(locale.id) }
        } label: { Label(title, systemImage: symbol) }.tint(.white)
    }
}

private struct TutorEditor: View {
    @ObservedObject var model: StudyModel
    @ObservedObject var download: QwenDownload
    @Environment(\.scenePhase) private var phase
    @State private var availability = ""
    @State private var confirmDownload = false
    @State private var downloadChoice: TutorKind = .qwen
    @State private var confirmRemoval = false
    @State private var showLicense = false
    private var w: Vocabulary { model.words }
    private var canResume: Bool { download.received > 0 && !download.installed }
    private var megabytes: String {
        let value = download.received / 1_000_000
        return "\(value) / \(QwenPackage.size / 1_000_000) MB"
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelBar(title: w["tutor"], close: w["close"]) { Color.clear.frame(height: 1) }
            List {
                Section {
                    option(.automatic, w["autoTutor"]) { model.selectTutor(.automatic) }
                    Text(w["autoTutorInfo"]).font(.footnote).foregroundStyle(Color.muted)
                    if model.settings.tutor == .automatic {
                        if model.isConfigured {
                            Label(model.activeTutor == .apple ? "Apple Intelligence" : "Qwen 3", systemImage: "waveform")
                                .font(.subheadline)
                        }
                        if QwenEngine.supported && !download.installed { transferControls(for: .automatic) }
                    }
                }.listRowBackground(Color.surface)
                Section {
                    option(.apple, "Apple Intelligence") { model.selectTutor(.apple) }
                    Text(w[availability]).font(.footnote).foregroundStyle(Color.muted)
                    if availability == "ready" &&
                        Tutor.localStatus(model.language, target: model.settings.interface) == "targetUnsupported" {
                        Text(w["helpUnavailable"]).font(.footnote).foregroundStyle(Color.muted)
                    }
                }.listRowBackground(Color.surface)
                Section {
                    option(.qwen, "Qwen 3 · 1.7B · 4 bit") {
                        requestQwen(for: .qwen)
                    }.disabled(download.running || !QwenEngine.supported)
                    Text(w[QwenEngine.supported ? "qInfo" : "qUnsupported"])
                        .font(.footnote).foregroundStyle(Color.muted)
                    if model.settings.tutor != .automatic && QwenEngine.supported && !download.installed {
                        transferControls(for: .qwen)
                    }
                    if !download.running && download.received > 0 {
                        Button(role: .destructive) { confirmRemoval = true } label: {
                            Label(w["delete"] + " · Qwen 3", systemImage: "trash")
                        }
                    }
                }.listRowBackground(Color.surface)
                Section {
                    Button { showLicense = true } label: {
                        Label("Qwen 3 · Apache 2.0", systemImage: "doc.text")
                    }
                }.listRowBackground(Color.surface)
            }.scrollContentBackground(.hidden)
        }
        .onAppear { availability = model.localStatus }
        .onChange(of: phase) { _, next in
            if next == .active { availability = model.localStatus }
        }
        .alert(downloadChoice == .automatic ? "Qwen 3 · " + w["autoTutor"] : w["qAsk"], isPresented: $confirmDownload) {
            Button(w["no"], role: .cancel) {}
            Button(w["qDownload"]) { model.installQwen(selecting: downloadChoice) }
        } message: { Text(w["qInfo"]) }
        .alert(w["qRemove"], isPresented: $confirmRemoval) {
            Button(w["no"], role: .cancel) {}
            Button(w["delete"], role: .destructive) { model.removeQwen() }
        }
        .sheet(isPresented: $showLicense) {
            VStack(spacing: 0) {
                PanelBar(title: "Apache 2.0", close: w["close"]) { Color.clear.frame(height: 1) }
                ScrollView {
                    if let file = Bundle.main.url(forResource: "Qwen-LICENSE", withExtension: "txt"),
                       let license = try? String(contentsOf: file, encoding: .utf8) {
                        Text(verbatim: license).font(.footnote).textSelection(.enabled).padding()
                    }
                }
            }.presentationBackground(Color.ink)
        }
    }

    private func option(_ kind: TutorKind, _ name: String, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack {
                Text(verbatim: name).font(.headline)
                Spacer()
                Image(systemName: model.settings.tutor == kind ? "checkmark.circle.fill" : "circle")
            }.contentShape(Rectangle())
        }.accessibilityAddTraits(model.settings.tutor == kind ? .isSelected : [])
    }

    private func requestQwen(for choice: TutorKind) {
        if download.installed { model.selectTutor(choice) }
        else if canResume { model.installQwen(selecting: choice) }
        else {
            downloadChoice = choice
            confirmDownload = true
        }
    }

    @ViewBuilder private func transferControls(for choice: TutorKind) -> some View {
        if download.running || canResume {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(download.received), total: Double(QwenPackage.size)).tint(.white)
                Text(megabytes).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
            }
        }
        if download.running {
            Button { download.pause() } label: { Label(w["qPause"], systemImage: "pause.circle") }
        } else {
            let title = w[canResume ? "qResume" : "qDownload"]
            Button { requestQwen(for: choice) } label: {
                Label(choice == .automatic ? "\(title) Qwen 3 · \(QwenPackage.size / 1_000_000) MB" : title,
                      systemImage: "arrow.down.circle")
            }
        }
        if let failure = download.failure {
            Text(w[failure.rawValue]).font(.footnote).foregroundStyle(Color.incomplete)
        }
    }
}
