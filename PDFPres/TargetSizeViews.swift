import SwiftUI

/// Célméret-gyorsgombok (MB-ban).
enum TargetPresets {
    static let megabytes: [Double] = [0.3, 0.5, 0.75, 1, 1.5, 2, 5, 10, 25]

    static func label(_ megabytes: Double) -> String {
        if megabytes < 1 {
            return "\(Int((megabytes * 1000).rounded())) KB"
        }
        return "\(megabytes.formatted(.number)) MB"
    }

    static func help(_ megabytes: Double) -> String? {
        switch megabytes {
        case 1: "Gyakori feltöltési korlát"
        case 10: "E-mail melléklet"
        case 25: "Gmail mellékletkorlát"
        default: nil
        }
    }

    static func bytes(_ megabytes: Double) -> Int64 {
        Int64(megabytes * 1_000_000)
    }
}

/// 3×3-as gombrács a célméretekhez.
struct TargetPresetGrid: View {
    let selected: Double?
    let isEnabled: (Double) -> Bool
    let action: (Double) -> Void

    init(
        selected: Double?,
        isEnabled: @escaping (Double) -> Bool = { _ in true },
        action: @escaping (Double) -> Void
    ) {
        self.selected = selected
        self.isEnabled = isEnabled
        self.action = action
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(TargetPresets.megabytes, id: \.self) { megabytes in
                presetButton(megabytes)
                    .help(TargetPresets.help(megabytes) ?? "")
                    .disabled(!isEnabled(megabytes))
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func presetButton(_ megabytes: Double) -> some View {
        let button = Button {
            action(megabytes)
        } label: {
            Text(TargetPresets.label(megabytes))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
        }
        if selected == megabytes {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

/// Saját célméret megadása MB-ban.
struct CustomTargetField: View {
    let buttonTitle: String
    let action: (Double) -> Void
    @State private var megabytes: Double? = nil

    init(buttonTitle: String = "Keresés", action: @escaping (Double) -> Void) {
        self.buttonTitle = buttonTitle
        self.action = action
    }

    var body: some View {
        HStack(spacing: 6) {
            Text("Saját:")
                .foregroundStyle(.secondary)
            TextField("pl. 0,8", value: $megabytes, format: .number)
                .frame(width: 64)
                .multilineTextAlignment(.trailing)
                .onSubmit(run)
            Text("MB")
            Button(buttonTitle, action: run)
                .disabled((megabytes ?? 0) <= 0)
        }
        .controlSize(.small)
    }

    private func run() {
        guard let megabytes, megabytes > 0 else { return }
        action(megabytes)
    }
}
