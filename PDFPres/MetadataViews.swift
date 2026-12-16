import SwiftUI

struct MetadataField: Identifiable {
    let label: String
    let placeholder: String
    let text: Binding<String>
    var id: String { label }
}

/// Összecsukható „Metaadatok” rész: megtartás, törlés vagy átírás.
struct MetadataSection: View {
    let kind: Binding<MetadataKind>
    let fields: [MetadataField]
    let note: String
    @State private var isExpanded = false

    init(kind: Binding<MetadataKind>, fields: [MetadataField], note: String) {
        self.kind = kind
        self.fields = fields
        self.note = note
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Metaadatok", selection: kind) {
                    ForEach(MetadataKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if kind.wrappedValue == .replace {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                        ForEach(fields) { field in
                            GridRow {
                                Text(field.label)
                                    .foregroundStyle(.secondary)
                                    .gridColumnAlignment(.trailing)
                                TextField(field.placeholder, text: field.text)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                    .controlSize(.small)
                }

                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        } label: {
            HStack {
                Text("Metaadatok")
                    .font(.headline)
                Spacer()
                Text(kind.wrappedValue.rawValue)
                    .font(.callout)
                    .foregroundStyle(kind.wrappedValue == .keep ? .secondary : Color.accentColor)
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation { isExpanded.toggle() } }
        }
    }
}
