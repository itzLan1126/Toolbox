import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static let featureID = UTType(exportedAs: "com.itzlan.Toolbox.feature-id", conformingTo: .data)
}

struct FeaturesSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    /// Drag source for hover highlighting.
    @State private var dragging: String?
    /// Row the dragged one would take the place of; drives the highlight.
    @State private var dropTarget: String?
    /// Menu rows' frames in the Form's space, to map the drag location to a row.
    @State private var rowFrames: [String: CGRect] = [:]

    var body: some View {
        Form {
            Section("In Menu Bar") {
                ForEach(settings.menuFeatures, id: \.id) { feature in
                    row(feature, inMenu: true)
                        .contentShape(Rectangle())
                        .onDrag {
                            dragging = feature.id
                            let data = Data(feature.id.utf8)
                            let provider = NSItemProvider()
                            provider.registerDataRepresentation(forTypeIdentifier: UTType.featureID.identifier, visibility: .ownProcess) { completion in
                                completion(data, nil)
                                return nil
                            }
                            return provider
                        }
                        .background(GeometryReader { geo in
                            Color.clear.preference(key: RowFrames.self, value: [feature.id: geo.frame(in: .named(Self.space))])
                        })
                }
                if settings.menuFeatures.isEmpty { placeholder("No features in the menu bar") }
            }
            Section("Hidden from Menu Bar") {
                ForEach(settings.hiddenFeatures, id: \.id) { feature in
                    row(feature, inMenu: false)
                }
                if settings.hiddenFeatures.isEmpty { placeholder("No hidden features") }
            }
        }
        .formStyle(.grouped)
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(RowFrames.self) { rowFrames = $0 }
        // One drop zone for the whole page, so gaps and the space above/below the rows count too.
        .onDrop(of: [.featureID], delegate: ReorderDrop(
            hover: { y in
                let target = y.flatMap(target(at:))
                if target != dropTarget { withAnimation(.easeOut(duration: 0.12)) { dropTarget = target } }
            },
            perform: performDrop
        ))
        // The window can settle on a height below the content's, so fit the current rows and leave the Form scrollable (no `fixedSize`).
        .frame(minHeight: 385)
    }

    private static let space = "features"

    private func target(at y: CGFloat) -> String? {
        let ids = settings.menuFeatures.map(\.id)
        guard let dragging, let from = ids.firstIndex(of: dragging),
              let to = Self.reorderTarget(y: y, frames: ids.map { rowFrames[$0] ?? .null }, from: from) else { return nil }
        return ids[to]
    }

    /// Dragging up: the first row whose bottom is below the cursor, i.e. reached or passed.
    /// Dragging down: the last row whose top is above the cursor. Inside its own row: nil.
    static func reorderTarget(y: CGFloat, frames: [CGRect], from: Int) -> Int? {
        let own = frames[from]
        let to: Int?
        if y < own.minY { to = frames.indices.first { y < frames[$0].maxY } }
        else if y > own.maxY { to = frames.indices.last { y > frames[$0].minY } }
        else { to = nil }
        return to == from ? nil : to
    }

    /// `dragging` (set by `onDrag`) only picks the target slot; the moved id comes from the drop's own payload.
    private func performDrop(info: DropInfo) -> Bool {
        defer { dragging = nil; dropTarget = nil }
        guard let target = target(at: info.location.y),
              let provider = info.itemProviders(for: [.featureID]).first else { return false }

        let settings = settings
        provider.loadDataRepresentation(forTypeIdentifier: UTType.featureID.identifier) { data, error in
            guard error == nil, let data, let id = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                withAnimation { settings.moveMenuFeature(id, onto: target) }
            }
        }
        return true
    }

    private func row(_ feature: any Feature, inMenu: Bool) -> some View {
        let isTarget = inMenu && dropTarget == feature.id
        return HStack(spacing: 10) {
            Button {
                withAnimation { settings.setShownInMenu(feature.id, !inMenu) }
            } label: {
                Image(systemName: inMenu ? "minus.circle.fill" : "plus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(inMenu ? String(localized: "Hide from menu bar") : String(localized: "Show in menu bar"))

            FeatureIcon(feature: feature)

            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title)
                if let awake = feature as? KeepAwakeFeature, awake.needsBackgroundApproval {
                    permissionPrompt(String(localized: "Background Activity")) { awake.openApprovalSettings() }
                        .disabled(awake.isApplying)
                }
                let missing = feature.requiredPermissions.filter { !Permissions.isGranted($0) }
                ForEach(missing, id: \.self) { permission in
                    permissionPrompt(permission.title) { Permissions.openSystemSettings(for: permission) }
                }
            }

            Spacer()

            switch feature.control {
            case .selection(let selection):
                if let awake = selection as? KeepAwakeFeature, awake.isWaiting {
                    Button("Cancel") { awake.select(.never) }
                        .disabled(awake.isApplying)
                } else {
                    picker(selection)
                }
            case .toggle(let toggle):
                Toggle(toggle.title, isOn: Binding(get: { toggle.isOn }, set: toggle.setOn))
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            Image(systemName: isTarget ? "arrow.up.arrow.down" : "line.3.horizontal")
                .foregroundStyle(isTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .opacity(inMenu ? 1 : 0)
                .help("Drag to reorder")
        }
        .background {
            if isTarget {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.tint, lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.12)))
                    .padding(-5)
            }
        }
    }

    private func permissionPrompt(_ title: String, open: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Label("Needs \(title)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(.orange.opacity(0.15)))
            Button("Open System Settings", action: open)
                .controlSize(.small)
        }
    }

    /// Picker types vary by feature.
    private func picker(_ feature: some SelectionFeature) -> AnyView {
        AnyView(
            Picker(feature.title, selection: Binding(get: { feature.current }, set: { option in
                // Dismiss the picker before showing the alert.
                DispatchQueue.main.async { feature.select(option) }
            })) {
                ForEach(feature.options, id: \.self) { Text($0.title) }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(feature.isApplying)
        )
    }

    private func placeholder(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}

private struct RowFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Proposes `.move` so the cursor shows no "+" copy badge (`dropDestination` always proposes copy).
private struct ReorderDrop: DropDelegate {
    let hover: @MainActor (CGFloat?) -> Void
    let perform: @MainActor (DropInfo) -> Bool

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info.location.y)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { hover(nil) }
    func performDrop(info: DropInfo) -> Bool { perform(info) }
}

/// Tinted symbol on a soft square of the same tint.
private struct FeatureIcon: View {
    let feature: any Feature

    var body: some View {
        Image(systemName: feature.systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(feature.tint)
            .frame(width: 24, height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(feature.tint.opacity(0.16)))
    }
}

#Preview {
    FeaturesSettingsView()
        .environment(SettingsStore())
}
