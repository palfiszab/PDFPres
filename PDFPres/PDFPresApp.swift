import AppKit
import SwiftUI

@main
struct PDFPresApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppModel()

    var body: some Scene {
        Window("PDF Prés", id: "main") {
            ContentView()
                .environment(app)
                .frame(minWidth: 760, minHeight: 560)
                .onAppear { appDelegate.app = app }
        }
        .defaultSize(width: 960, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("A PDF Prés névjegye") { AboutPanel.show() }
            }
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

enum AboutPanel {
    @MainActor
    static func show() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: "Claude és Bakator fejlesztése",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "PDF Prés",
            .credits: credits,
        ])
        NSApp.activate()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Ha a fájlok előbb érkeznek, mint ahogy az ablak elkészül, itt várnak.
    private var pendingURLs: [URL] = []

    weak var app: AppModel? {
        didSet {
            guard let app, !pendingURLs.isEmpty else { return }
            let urls = pendingURLs
            pendingURLs.removeAll()
            MainActor.assumeIsolated { app.open(urls) }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Finder jobb klikk → Szolgáltatások → „Tömörítés PDF Prés-sel”
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { app?.cleanUpOnQuit() }
    }

    /// PDF-ek ráejtése a Dock ikonra, vagy „Megnyitás ezzel”.
    func application(_ application: NSApplication, open urls: [URL]) {
        deliver(urls)
    }

    /// A Finder Szolgáltatások menüjéből hívódik (Info.plist: NSServices).
    @objc func compressPDFs(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "Nem található PDF a kijelölésben." as NSString
            return
        }
        deliver(urls)
        NSApp.activate()
    }

    private func deliver(_ urls: [URL]) {
        if let app {
            MainActor.assumeIsolated { app.open(urls) }
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }
}
