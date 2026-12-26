import SwiftUI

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
        let color: Color = done ? .complete : .incomplete
        return Button {
            if model.book.warns(for: lesson) { pending = lesson } else { model.start(lesson) }
        } label: {
            HStack(spacing: 13) {
                Text(String(format: "%02d", lesson.id)).font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(color).frame(width: 33, height: 33).background(color.opacity(0.15), in: Circle())
                Text(w.title(lesson)).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(color)
            }
            .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 61)
            .background(color.opacity(done ? 0.15 : 0.13), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(color.opacity(0.32)))
        }.buttonStyle(Press()).accessibilityValue(Text(w[done ? "done" : "todo"]))
    }
    @ViewBuilder private var phrases: some View {
        if model.book.phrases.isEmpty {
            ContentUnavailableView(w["empty"], systemImage: "bookmark", description: Text(w["hintSave"]))
        } else {
            List {
                ForEach(model.book.phrases) { phrase in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(phrase.text).foregroundStyle(Color.white).textSelection(.enabled)
                        if let reading = Romanization.reading(phrase.text, code: model.language.id) {
                            Text(reading).foregroundStyle(Color.white).textSelection(.enabled)
                        }
                        Text(phrase.created, format: .dateTime.day().month(.wide).year())
                            .font(.caption).foregroundStyle(Color.muted)
                    }.padding(.vertical, 6).listRowBackground(Color.surface)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            model.library.deletePhrase(phrase.id, for: model.language)
                        } label: { Label(w["delete"], systemImage: "trash") }
                    }
                }
            }.scrollContentBackground(.hidden)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: StudyModel
    @State private var serverEditor = false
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
                    Button { serverEditor = true } label: {
                        HStack {
                            Label(w["tutor"], systemImage: "waveform")
                            Spacer()
                            Text(model.settings.server.isEmpty ? (model.isConfigured ? w["local"] : w["configureShort"]) : "ChatGPT")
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
                }.listRowBackground(Color.surface)
            }.scrollContentBackground(.hidden).listSectionSpacing(20)
        }.sheet(isPresented: $serverEditor) {
            ServiceEditor(model: model).presentationBackground(Color.ink)
        }
    }
    private func picker(_ title: String, symbol: String, selection: Binding<String>) -> some View {
        Picker(selection: selection) {
            ForEach(model.catalog.locales) { locale in Text(locale.name).tag(locale.id) }
        } label: { Label(title, systemImage: symbol) }.tint(.white)
    }
}

private struct ServiceEditor: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var availability = ""
    @State private var url = ""
    @State private var code = ""
    @State private var error: TutorIssue?
    @State private var remote = false
    private var w: Vocabulary { model.words }
    var body: some View {
        VStack(spacing: 0) {
            PanelBar(title: w["tutor"], close: w["close"]) {
                RoundButton(symbol: "checkmark", label: w["apply"], size: 44, active: true) {
                    do {
                        if remote && url.isEmpty { throw TutorIssue.invalid }
                        try model.configure(remote ? url : "", code: remote ? code : "")
                        dismiss()
                    } catch { self.error = error as? TutorIssue ?? .storage }
                }
            }
            Form {
                Section(w["local"]) {
                    Label(w[availability], systemImage: availability == "ready" ? "checkmark.circle" : "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                    if availability == "ready" &&
                        Tutor.localStatus(model.language, target: model.settings.interface) == "targetUnsupported" {
                        Text(w["helpUnavailable"]).font(.footnote).foregroundStyle(Color.muted)
                    }
                }.listRowBackground(Color.surface)
                Section {
                    Toggle(w["remote"] + " · ChatGPT", isOn: $remote).tint(.gray)
                    if remote {
                        TextField("https://…", text: $url).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: url) { before, after in
                                if !before.isEmpty && before != after { code = "" }
                            }
                        SecureField(w["code"] + " · Dilo-…", text: $code).textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } footer: { Text(w["privacy"]) }
                .listRowBackground(Color.surface)
                if let error { Text(w[error.rawValue]).foregroundStyle(Color.incomplete).listRowBackground(Color.surface) }
                Section {
                    if #available(iOS 18.2, *) {
                        Link(destination: URL(string: "https://support.apple.com/guide/iphone/iph00fd3c8c2/ios")!) {
                            Label(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ?
                                  "Siri · ChatGPT" : "Apple Intelligence & Siri · ChatGPT",
                                  systemImage: "arrow.up.right.square").foregroundStyle(.white)
                        }
                        Text(w["extensionInfo"]).font(.footnote).foregroundStyle(Color.muted)
                    } else {
                        Text("Siri · ChatGPT · iOS 18.2+").foregroundStyle(Color.muted)
                    }
                }.listRowBackground(Color.surface)
            }.scrollContentBackground(.hidden)
        }
        .onAppear {
            availability = model.localStatus
            url = model.settings.server
            remote = !url.isEmpty
            if let stored = AccessCode.read(), Preferences.isPairingCode(stored) { code = stored }
        }
        .onChange(of: phase) { _, next in
            if next == .active { availability = model.localStatus }
        }
    }
}
