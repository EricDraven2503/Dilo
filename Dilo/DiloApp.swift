import SwiftUI

@main
@MainActor
struct DiloApp: App {
    @StateObject private var model: StudyModel
    init() {
        guard let file = Bundle.main.url(forResource: "Catalog", withExtension: "json"),
              let catalog = try? Catalog.load(file) else {
            fatalError("Missing or invalid bundled Catalog.json")
        }
        _model = StateObject(wrappedValue: StudyModel(catalog: catalog))
    }
    var body: some Scene {
        WindowGroup {
            Room(model: model, voice: model.voice)
                .environment(\.locale, Locale(identifier: model.settings.interface == "yue" ? "zh-HK" : model.settings.interface))
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}
