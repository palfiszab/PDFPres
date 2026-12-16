import AppKit
import PDFKit
import SwiftUI

enum CompareMode: String, CaseIterable, Identifiable {
    case result = "Tömörített"
    case original = "Eredeti"
    case sideBySide = "Egymás mellett"
    var id: Self { self }
}

/// Előtte/utána összehasonlítás: tömörített, eredeti, vagy a kettő egymás mellett,
/// összehangolt görgetéssel és nagyítással.
struct CompareView: View {
    @Environment(CompressorModel.self) private var model
    @AppStorage("compareMode") private var mode: CompareMode = .sideBySide
    @State private var sync = PDFSyncGroup()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            content
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Nézet", selection: $mode) {
                ForEach(CompareMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer()

            ControlGroup {
                Button { sync.zoomOut() } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .help("Kicsinyítés (⌘−)")
                .keyboardShortcut("-")

                Button { sync.zoomIn() } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .help("Nagyítás (⌘+)")
                .keyboardShortcut("+")

                Button("Illesztés") { sync.fit() }
                    .help("Teljes oldalszélesség (⌘0)")
                    .keyboardShortcut("0")
            }
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .result:
            pane(model.resultDocument, title: "Tömörített", size: model.resultDocumentSize)
        case .original:
            pane(model.originalDocument, title: "Eredeti", size: model.originalSize)
        case .sideBySide:
            HStack(spacing: 1) {
                pane(model.originalDocument, title: "Eredeti", size: model.originalSize)
                pane(model.resultDocument, title: "Tömörített", size: model.resultDocumentSize)
            }
            .background(Color(nsColor: .separatorColor))
        }
    }

    @ViewBuilder
    private func pane(_ document: PDFDocument?, title: String, size: Int64?) -> some View {
        if let document {
            SyncedPDFView(document: document, sync: sync)
                .overlay(alignment: .topLeading) {
                    badge(title: title, size: size)
                }
        } else {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("\(title): készül…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
    }

    private func badge(title: String, size: Int64?) -> some View {
        HStack(spacing: 4) {
            Text(title)
            if let size {
                Text("· \(size.formatted(.byteCount(style: .file)))")
                    .monospacedDigit()
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .padding(8)
        .allowsHitTesting(false)
    }
}

// MARK: - PDF nézet, amely együtt mozog a társaival

struct SyncedPDFView: NSViewRepresentable {
    let document: PDFDocument
    let sync: PDFSyncGroup

    func makeCoordinator() -> PDFSyncGroup { sync }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .underPageBackgroundColor
        view.document = document
        sync.register(view)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        // Új eredmény érkezett: ugyanott maradunk, ahol eddig voltunk.
        let state = PDFSyncGroup.state(of: view)
        view.document = document
        sync.rebind(view, restoring: state)
    }

    static func dismantleNSView(_ view: PDFView, coordinator: PDFSyncGroup) {
        coordinator.unregister(view)
    }
}

/// Összehangolja a nagyítást és a görgetést több PDFView között.
@MainActor
final class PDFSyncGroup {
    struct ViewState {
        var scale: CGFloat
        var autoScales: Bool
        var origin: CGPoint
    }

    private struct Entry {
        weak var view: PDFView?
        var observers: [NSObjectProtocol]
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    private var isSyncing = false
    /// A legutóbbi állapot, hogy nézetváltáskor ne ugorjunk vissza az elejére.
    private var lastState: ViewState?

    // MARK: Regisztráció

    func register(_ view: PDFView) {
        bind(view)
        if let lastState {
            restoreLater(lastState, on: view)
        }
    }

    func rebind(_ view: PDFView, restoring state: ViewState) {
        unregister(view)
        bind(view)
        restoreLater(lastState ?? state, on: view)
    }

    func unregister(_ view: PDFView) {
        guard let entry = entries.removeValue(forKey: ObjectIdentifier(view)) else { return }
        entry.observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func bind(_ view: PDFView) {
        let center = NotificationCenter.default
        var observers: [NSObjectProtocol] = []

        // queue: nil → szinkron hívás a küldő (fő) szálon, így az isSyncing védelem működik.
        observers.append(center.addObserver(forName: .PDFViewScaleChanged, object: view, queue: nil) { [weak self, weak view] _ in
            MainActor.assumeIsolated {
                guard let self, let view else { return }
                self.propagate(from: view)
            }
        })

        if let clipView = Self.scrollView(of: view)?.contentView {
            clipView.postsBoundsChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clipView, queue: nil) { [weak self, weak view] _ in
                MainActor.assumeIsolated {
                    guard let self, let view else { return }
                    self.propagate(from: view)
                }
            })
        }

        entries[ObjectIdentifier(view)] = Entry(view: view, observers: observers)
    }

    /// A dokumentum betöltése után a PDFView a következő körben rendezi el az oldalakat,
    /// ezért a pozíciót csak utána állítjuk vissza.
    private func restoreLater(_ state: ViewState, on view: PDFView) {
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view else { return }
            self.apply(state, to: view)
        }
    }

    // MARK: Összehangolás

    private func propagate(from source: PDFView) {
        guard !isSyncing else { return }
        let state = Self.state(of: source)
        lastState = state
        for entry in entries.values {
            guard let view = entry.view, view !== source else { continue }
            apply(state, to: view)
        }
    }

    private func apply(_ state: ViewState, to view: PDFView) {
        let wasSyncing = isSyncing
        isSyncing = true
        defer { isSyncing = wasSyncing }

        if state.autoScales {
            view.autoScales = true
        } else {
            view.autoScales = false
            if abs(view.scaleFactor - state.scale) > 0.0001 {
                view.scaleFactor = state.scale
            }
        }
        view.layoutDocumentView()
        if let scrollView = Self.scrollView(of: view) {
            scrollView.contentView.scroll(to: state.origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    // MARK: Nagyítás

    private var anyView: PDFView? {
        entries.values.lazy.compactMap(\.view).first
    }

    func zoomIn() { anyView?.zoomIn(nil) }
    func zoomOut() { anyView?.zoomOut(nil) }

    func fit() {
        lastState = nil
        let wasSyncing = isSyncing
        isSyncing = true
        defer { isSyncing = wasSyncing }
        for entry in entries.values {
            entry.view?.autoScales = true
        }
    }

    // MARK: Segéd

    static func state(of view: PDFView) -> ViewState {
        ViewState(
            scale: view.scaleFactor,
            autoScales: view.autoScales,
            origin: scrollView(of: view)?.contentView.bounds.origin ?? .zero
        )
    }

    static func scrollView(of view: PDFView) -> NSScrollView? {
        if let scrollView = view.documentView?.enclosingScrollView {
            return scrollView
        }
        return view.subviews.lazy.compactMap { $0 as? NSScrollView }.first
    }
}
