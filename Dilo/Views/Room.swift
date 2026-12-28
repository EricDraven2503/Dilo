import SwiftUI
import AVFoundation

struct Room: View {
    @ObservedObject var model: StudyModel
    @ObservedObject var voice: Voice
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var w: Vocabulary { model.words }
    private var vocal: Bool { model.settings.voice }
    private var recording: Bool { voice.recording }
    @State private var started = false
    @State private var lastTutorRevision = 0
    @State private var lastTarget = ""
    @State private var restartLesson = false
    @State private var showingObjectives = false

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 650
            VStack(spacing: compact ? 6 : 12) {
                header
                if let lesson = model.dialog.lesson {
                    lessonTitle(lesson)
                }
                if vocal { listener(compact: compact) } else { transcript }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(w["thinking"]).font(.footnote).foregroundStyle(Color.muted)
                        RoundButton(symbol: "xmark", label: w["stop"], size: 44) { model.stopReply() }
                    }
                } else if !recording && model.issue == nil && (model.needsReply || model.dialog.canRephrase) {
                    Button { model.askAgain() } label: {
                        Label(w[model.needsReply ? "retry" : "askAgain"],
                              systemImage: model.needsReply ? "arrow.clockwise" : "arrow.triangle.2.circlepath")
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.muted)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(Press())
                }
                if let issue = model.issue { issueView(issue) }
                if model.dialog.finished {
                    completion
                } else if !vocal {
                    if typing && model.feedback == "rephrase" {
                        Text(w["rephrase"]).font(.footnote).foregroundStyle(Color.muted)
                            .multilineTextAlignment(.center).padding(.horizontal, 18)
                    }
                    composer
                }
                if !typing {
                    selector
                    controls(compact: compact)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 6).padding(.bottom, compact ? 4 : 12)
        }
        .background(Color.ink.ignoresSafeArea())
        .background {
            if let batch = model.translationBatch, !batch.savedPhrases {
                SystemTranslation(model: model, batch: batch).id(batch.id)
            }
        }
        .sheet(item: $model.panel, onDismiss: {
            if lastTutorRevision != model.tutorRevision || lastTarget != model.settings.target {
                lastTutorRevision = model.tutorRevision
                lastTarget = model.settings.target
                model.retry()
            }
        }) { panel in
            Group {
                switch panel {
                case .course, .library: LibraryView(model: model, startOnCourse: panel == .course)
                case .language: LanguagePicker(model: model).presentationDetents([.medium, .large])
                case .settings: SettingsView(model: model)
                }
            }.presentationBackground(Color.ink).presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scene) { _, new in
            model.foreground = new == .active
            if new == .background { model.suspend() }
            if new == .active { model.becameActive() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            model.releaseQwen()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            if recording || voice.phase == .speaking { voice.cancel() }
        }
        .onAppear {
            guard !started else { return }
            started = true
            lastTutorRevision = model.tutorRevision
            lastTarget = model.settings.target
            model.resume()
        }
        .confirmationDialog(w["restart"], isPresented: $restartLesson, titleVisibility: .visible) {
            Button(w["restart"], role: .destructive) {
                if let lesson = model.dialog.lesson { model.start(lesson, restart: true) }
            }
            Button(w["no"], role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: model.book.passed.count)
        .sensoryFeedback(.selection, trigger: model.book.phrases.count)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { typing = false; model.panel = .library } label: {
                DictionaryGlyph().frame(width: 46, height: 46).background(Color.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Color.hairline)).contentShape(Circle())
            }.buttonStyle(Press()).accessibilityLabel(Text(w["library"]))
            Spacer(minLength: 0)
            Button { typing = false; model.panel = .language } label: {
                HStack(spacing: 8) {
                    Text(model.language.flag).font(.system(size: 23))
                    Text(w.name(of: model.language)).font(.system(size: 20, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.62)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.muted)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(Press()).accessibilityHint(Text(w["learn"]))
            Spacer(minLength: 0)
            RoundButton(symbol: "gearshape", label: w["settings"]) { typing = false; model.panel = .settings }
        }.padding(.horizontal, 20)
    }

    private func lessonTitle(_ lesson: Lesson) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                Button { typing = false; model.panel = .course } label: {
                    HStack(spacing: 9) {
                        Badge(band: lesson.band, size: 29)
                        Text(String(format: "%02d", lesson.id)).foregroundStyle(Color.muted)
                        Text(w.title(lesson)).lineLimit(2).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.down").font(.caption2)
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 38)
                }.buttonStyle(Press())
                Spacer(minLength: 0)
                Text("\(model.dialog.turns)/\(lesson.band.maximum)")
                    .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                if !model.dialog.finished {
                    RoundButton(symbol: "arrow.counterclockwise", label: w["restart"], size: 44) { restartLesson = true }
                }
            }
            if !model.dialog.finished {
                let hint = model.dialog.suggestion(in: w)
                let active = model.dialog.activeObjective
                Button {
                    typing = false
                    showingObjectives = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: active == nil ? "lightbulb" : "target")
                        if let active { Text("\(active)/3").monospacedDigit() }
                        Text(hint ?? w["skills"]).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "list.bullet").accessibilityHidden(true)
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(active == nil ? Color.muted : .white)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Press()).accessibilityHint(Text(w["skills"]))
                .sheet(isPresented: $showingObjectives) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(w["skills"]).font(.title2.bold()).padding(.horizontal, 18)
                            objectives(lesson)
                        }.padding(.vertical, 30)
                    }
                    .presentationDetents([.medium, .large]).presentationBackground(Color.ink)
                    .presentationDragIndicator(.visible).preferredColorScheme(.dark)
                }
            }
        }.padding(.horizontal, 18)
    }

    private struct PlaybackPosition: Equatable {
        let line: UUID
        let size: CGSize
        let translation: String?
        let partCount: Int
    }

    private var playbackControls: some View {
        HStack(spacing: 12) {
            RoundButton(symbol: voice.phase == .speaking ? "stop.fill" : "speaker.wave.2",
                        label: w[voice.phase == .speaking ? "stop" : "listen"], size: 44) { model.replay() }
            RoundButton(symbol: "tortoise.fill", label: w["slowPlayback"], size: 44,
                        active: model.replaySpeed == .slow) { model.toggleSlowPlayback() }
                .accessibilityValue(Text(model.replaySpeed.rawValue, format: .percent.precision(.fractionLength(0))))
                .accessibilityAddTraits(model.replaySpeed == .slow ? .isSelected : [])
        }.disabled(model.busy)
    }

    private func listener(compact: Bool) -> some View {
        GeometryReader { geo in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 10) {
                        Spacer(minLength: 0)
                        AudioWave(history: voice.history,
                                  running: (voice.phase == .listening || voice.phase == .speaking) && model.foreground && model.panel == nil,
                                  label: w[recording || voice.phase == .speaking ? "stop" : "listen"]) {
                            if voice.phase == .listening { voice.stopListening() }
                            else if !recording { model.replay() }
                        }
                        .disabled(model.busy || voice.phase == .permission || voice.phase == .finishing ||
                                  (!recording && model.dialog.lines.last?.user != false))
                        .frame(height: max(68, min(208, geo.size.height * 0.46)))
                        if recording {
                            if voice.partial.isEmpty {
                                Text(w[voice.listeningForTranslation ? "dictateTranslation" : "listening"])
                                    .font(.title3.weight(.medium))
                            } else {
                                spokenPhrase(voice.partial, translation: nil, code: voice.listeningCode)
                            }
                        } else if let line = model.dialog.lines.last, line.user {
                            spokenPhrase(line.text, translation: nil, code: line.helpSource ?? line.helpLanguage)
                        } else if let line = model.dialog.lastTutor {
                            let parts = line.playbackParts(in: model.language, speed: model.replaySpeed)
                            let translation = model.replaySpeed == .slow ? nil : model.translation(for: line)
                            ForEach(parts) { part in
                                spokenPhrase(part.text, translation: translation, code: part.code)
                            }
                            playbackControls
                                .id("voice-playback")
                                .task(id: PlaybackPosition(line: line.id, size: geo.size,
                                                           translation: translation, partCount: parts.count)) {
                                    // Wait for text, romanization and late translations to be laid out.
                                    await Task.yield()
                                    guard !Task.isCancelled else { return }
                                    reader.scrollTo("voice-playback", anchor: .bottom)
                                }
                        } else if !model.busy && !model.needsReply {
                            Text(w["tap"]).font(.title3).foregroundStyle(Color.muted)
                        }
                        reviewNote
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.center)
                    .frame(width: geo.size.width).frame(minHeight: geo.size.height)
                }
                .defaultScrollAnchor(model.dialog.finished || recording ? nil : .bottom)
                .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            }
        }.frame(maxHeight: .infinity)
    }

    private func spokenPhrase(_ text: String, translation: String?, code: String? = nil) -> some View {
        let reading = Romanization.reading(text, code: code ?? model.language.id)
        let other = translation == text ? nil : translation
        return VStack(spacing: 7) {
            Text(reading == nil ? (other ?? text) : text)
                .font(.system(.title2, design: .rounded, weight: .semibold))
            if let reading {
                Text(reading).font(.title3)
                if let other { Text(other).font(.body).foregroundStyle(Color.muted) }
            }
            if let other, let latin = Romanization.reading(other, code: model.settings.target) {
                Text(latin).font(.body)
            }
        }.foregroundStyle(Color.white)
            .padding(.horizontal, 24).fixedSize(horizontal: false, vertical: true)
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 15) {
                    ForEach(model.dialog.lines) { line in
                        let lightBubble = line.user && Romanization.reading(line.text, code: line.helpSource ?? line.helpLanguage ?? model.language.id) == nil
                        let fill: Color = lightBubble ? .white : (line.user ? Color(white: 0.24) : .surface)
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(line.parts(in: model.language)) { part in
                                Text(part.text).fontWeight(part.id == .example ? .semibold : .regular)
                                    .foregroundStyle(lightBubble ? Color.ink : .white)
                                if let latin = Romanization.reading(part.text, code: part.code) {
                                    Text(latin).foregroundStyle(Color.white)
                                }
                            }
                            if let translation = model.translation(for: line), translation != line.text {
                                Text(translation).font(.subheadline).foregroundStyle(Color.muted)
                                if let latin = Romanization.reading(translation, code: model.settings.target) {
                                    Text(latin).font(.subheadline).foregroundStyle(Color.white)
                                }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(fill, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .padding(line.user ? .leading : .trailing, 38)
                        .frame(maxWidth: .infinity, alignment: line.user ? .trailing : .leading)
                        .textSelection(.enabled)
                    }
                    reviewNote
                    Color.clear.frame(height: 1).id("end")
                }.padding(.horizontal, 20).padding(.top, 10)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { typing = false }
            .onChange(of: model.dialog.lines.last?.id) { _, _ in
                withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { reader.scrollTo("end") }
            }
        }.frame(maxHeight: .infinity)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if typing {
                RoundButton(symbol: "keyboard.chevron.compact.down", label: w["close"], size: 44) { typing = false }
            }
            TextField(w["write"], text: $model.dialog.draft, axis: .vertical)
                .focused($typing).lineLimit(1...4).textInputAutocapitalization(.sentences)
                .padding(.vertical, 12).padding(.horizontal, 17).background(Color.surface, in: RoundedRectangle(cornerRadius: 23))
            RoundButton(symbol: "arrow.up", label: w["send"], size: 45, active: true) {
                model.send(model.dialog.draft)
            }.disabled(!model.canSend || model.dialog.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(model.canSend && !model.dialog.draft.isEmpty ? 1 : 0.45)
        }.padding(.horizontal, 18)
    }

    @ViewBuilder private var reviewNote: some View {
        if model.dialog.finished, let review = model.dialog.review, !review.feedback.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(review.feedback)
                if let reading = Romanization.reading(review.feedback, code: model.language.id) { Text(reading) }
                if model.settings.translating, let translation = model.reviewTranslation {
                    Text(translation).foregroundStyle(Color.muted)
                    if let latin = Romanization.reading(translation, code: model.settings.target) { Text(latin) }
                }
            }.font(.subheadline).foregroundStyle(Color.white).padding(14)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 12).fixedSize(horizontal: false, vertical: true)
        }
        if model.dialog.finished, let lesson = model.dialog.lesson, model.dialog.review != nil {
            objectives(lesson)
        }
    }

    private func objectives(_ lesson: Lesson) -> some View {
        let rows = w.objectives ?? model.catalog.vocabulary(model.language.id).invitations
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(lesson.steps.indices, id: \.self) { index in
                let number = index + 1
                let met = model.dialog.review?.evidence[number] != nil
                let active = model.dialog.activeObjective == number
                let title = rows?[lesson.id - 1][index] ?? lesson.steps[index].skill
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: met ? "checkmark.circle.fill" : active ? "target" : "\(number).circle")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                        if w.objectives == nil, let reading = Romanization.reading(title, code: model.language.id) {
                            Text(reading)
                        }
                    }
                }
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(met ? Color.complete : active ? Color.white : Color.muted)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading).padding(.horizontal, 18).padding(.vertical, 6)
    }

    private var completion: some View {
        let result = model.dialog.outcome ?? .ungraded
        return HStack(spacing: 9) {
            Image(systemName: result == .passed ? "checkmark.circle.fill" :
                    (result == .practice ? "arrow.clockwise.circle" : "questionmark.circle"))
                .foregroundStyle(result == .passed ? Color.complete : Color.muted)
            VStack(alignment: .leading, spacing: 3) {
                Text(w[result.rawValue]).font(.headline)
                if let review = model.dialog.review {
                    Text("\(w["skills"]) \(review.evidence.count)/3").font(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer()
            RoundButton(symbol: "arrow.counterclockwise", label: w["restart"], size: 44) {
                if let lesson = model.dialog.lesson { model.start(lesson, restart: true) }
            }
            RoundButton(symbol: "list.bullet", label: w["course"], size: 44) { model.panel = .course }
        }.padding(.horizontal, 24).onAppear { typing = false }
    }

    private func issueView(_ issue: TutorIssue) -> some View {
        let settings = issue == .configure || issue == .helpUnavailable || issue == .qMissing || issue == .qUnsupported
        return HStack(spacing: 8) {
            Text(w[issue.rawValue]).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            if settings || model.needsReply || issue == .replyInterrupted || issue == .translationFailed || issue == .qMemory {
                RoundButton(symbol: settings ? "gearshape" : "arrow.clockwise",
                            label: w[settings ? "settings" : "retry"], size: 44) {
                    typing = false
                    if settings { model.panel = .settings } else { model.retry() }
                }.disabled(model.busy || recording)
            }
            RoundButton(symbol: "xmark", label: w["close"], size: 44) { model.dismissIssue() }
        }.padding(.horizontal, 20)
    }

    private var selector: some View {
        HStack(spacing: 3) {
            segment(false, "bubble.left.and.bubble.right", w["free"]) { model.free() }
            segment(true, "graduationcap", w["guided"]) { model.panel = .course }
        }.padding(5)
            .background(Color.surface, in: Capsule()).overlay(Capsule().strokeBorder(Color.hairline))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
            .frame(maxWidth: 360).padding(.horizontal, 17)
    }
    private func segment(_ guided: Bool, _ image: String, _ title: String, perform: @escaping () -> Void) -> some View {
        let on = (model.dialog.lesson != nil) == guided
        return Button(action: perform) {
            HStack(spacing: 6) {
                Image(systemName: image).font(.system(size: 15, weight: .medium))
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.66)
            }.frame(maxWidth: .infinity, minHeight: 42)
                .padding(.horizontal, 5).foregroundStyle(on ? Color.ink : .muted)
                .background(on ? Color.white : .clear, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func controls(compact: Bool) -> some View {
        let large: CGFloat = compact ? 78 : 94
        let small: CGFloat = 44
        let gap: CGFloat = compact ? 8 : 13
        let offset = small + gap
        return VStack(spacing: compact ? 5 : 11) {
            HStack(alignment: .bottom, spacing: 0) {
                RoundButton(symbol: "translate", label: w["translate"], size: 56, active: model.settings.translating) {
                    model.toggleTranslation()
                }.accessibilityValue(Text(model.settings.translating ? model.destination.name : "–"))
                    .padding(.bottom, (large - 56) / 2)
                Spacer()
                ZStack(alignment: .top) {
                    ForEach([true, false], id: \.self) { isMic in
                        let primary = vocal == isMic
                        let size = primary ? large : small
                        let active = primary && isMic && recording
                        let fill: Color = primary ? (active ? .incomplete : .white) : .surface
                        let symbol = isMic ? (active ? "stop.fill" : "mic.fill") : "text.bubble.fill"
                        let icon = Image(systemName: symbol)
                            .font(.system(size: primary ? large * 0.4 : 18, weight: .medium))
                            .foregroundStyle(primary ? Color.ink : .white)
                            .frame(width: size, height: size).background(fill, in: Circle())
                            .overlay(Circle().strokeBorder(Color.hairline))
                            .overlay(Circle().strokeBorder(Color.white.opacity(primary ? 0.13 : 0), lineWidth: 1.3).padding(-6))
                            .contentShape(Circle())
                        Group {
                            if primary && !isMic {
                                icon.accessibilityLabel(Text(w["textMode"])).accessibilityAddTraits(.isImage)
                            } else if primary && !active {
                                icon.gesture(LongPressGesture(minimumDuration: 0.5).exclusively(before: TapGesture())
                                    .onEnded { gesture in
                                        switch gesture {
                                        case .first: model.microphone(forTranslation: true)
                                        case .second: model.microphone()
                                        }
                                    })
                                    .disabled(!model.canSend)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityLabel(Text(w["tap"]))
                                    .accessibilityAction { model.microphone() }
                                    .accessibilityAction(named: Text(w["dictateTranslation"])) { model.microphone(forTranslation: true) }
                            } else {
                                Button {
                                    if primary { model.microphone() }
                                    else {
                                        withAnimation(reduced ? nil : .spring(duration: 0.45, bounce: 0.22)) { model.switchMode() }
                                    }
                                } label: { icon }
                                .buttonStyle(Press()).disabled(primary && !model.canSend)
                                .accessibilityLabel(Text(w[primary ? (active ? "stop" : "tap") : (isMic ? "voiceMode" : "textMode")]))
                            }
                        }.offset(y: primary ? offset : 0)
                    }
                }.frame(width: large, height: large + offset, alignment: .top)
                Spacer()
                RoundButton(symbol: model.lastSaved ? "bookmark.fill" : "bookmark",
                            label: w["save"], size: 56, active: model.lastSaved) { model.save() }
                    .disabled(model.lastSaved || model.dialog.lastUser == nil || recording)
                    .opacity(model.dialog.lastUser == nil ? 0.58 : 1).padding(.bottom, (large - 56) / 2)
            }.frame(maxWidth: 308).padding(.horizontal, 34)
            Text(hint).font(.footnote.weight(.medium)).foregroundStyle(Color.muted)
                .lineLimit(1).minimumScaleFactor(0.74)
        }.padding(.top, compact ? 0 : 5)
    }
    private var hint: String {
        if let result = model.feedback { return w[result] }
        if let result = model.dialog.outcome { return w[result.rawValue] }
        if model.busy { return w["thinking"] }
        if recording {
            return w[voice.listeningForTranslation && !voice.partial.isEmpty ? "dictateTranslation" : "stop"]
        }
        if !vocal { return w["textMode"] }
        return w["tapHelp"]
    }
}
