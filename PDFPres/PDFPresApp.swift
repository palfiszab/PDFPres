import SwiftUI

@main
struct PDFPresApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = CompressorModel()

    var body: some Scene {
        Window("PDF Prés", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 500)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 900, height: 620)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Megnyitás…") { model.presentOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Mentés…") { model.presentSavePanel() }
                    .keyboardShortcut("s")
                    .disabled(!model.canSave)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: CompressorModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model?.cleanUpOnQuit() }
    }

    /// PDF ráejtése a Dock ikonra.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        MainActor.assumeIsolated { model?.load(url) }
    }
}
