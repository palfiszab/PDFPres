import SwiftUI

@main
struct PDFPresApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppModel()

    var body: some Scene {
        Window("PDF Prés", id: "main") {
            ContentView()
                .environment(app)
                .frame(minWidth: 760, minHeight: 640)
                .onAppear { appDelegate.app = app }
        }
        .defaultSize(width: 960, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Megnyitás…") { app.presentOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button(app.batch == nil ? "Mentés másként…" : "Mentés mappába…") { app.save() }
                    .keyboardShortcut("s")
                    .disabled(!app.canSave)
                Button(app.batch == nil ? "Mentés az eredeti mellé" : "Mentés az eredetik mellé") {
                    app.saveNextToOriginal()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!app.canSave)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var app: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { app?.cleanUpOnQuit() }
    }

    /// PDF-ek ráejtése a Dock ikonra.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { app?.open(urls) }
    }
}
