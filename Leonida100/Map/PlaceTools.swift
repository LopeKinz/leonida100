import SwiftUI

/// The same actions are available from the map and a mission, always in the active profile.
struct PlaceTools: View {
    let data: GameData
    let marker: GameData.PlacedMarker
    let id: String
    @Environment(ProgressStore.self) private var progress
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var edit = false
    @State private var copied = false

    var body: some View {
        let saved = progress.active.savedPlaces.contains(id)
        let mine = progress.active.safeCodes[id]
        let code = mine ?? marker.point.code
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            Button {
                progress.undoable(saved ? ui("Place removed") : ui("Place saved")) { progress.toggleSavedPlace(id) }
            } label: {
                action(saved ? ui("Saved") : ui("Save place"), symbol: saved ? "bookmark.fill" : "bookmark")
            }
            .accessibilityValue(saved ? ui("Saved") : ui("Not saved"))
            .accessibilityAddTraits(.isToggle)
            if let code {
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    action(copied ? ui("Copied") : ui("Copy"), symbol: copied ? "checkmark" : "doc.on.doc")
                }
                .accessibilityLabel(copied ? ui("Copied") : ui("Copy code"))
                .sensoryFeedback(.success, trigger: copied)
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled { copied = false }
                }
            }
            if marker.layer.key == MapLayerInfo.safes {
                Button { edit = true } label: {
                    action(ui("My code"), symbol: mine == nil ? "key" : "key.fill")
                }
                .accessibilityLabel(mine == nil ? ui("Add my safe code") : ui("Edit my safe code"))
                .accessibilityIdentifier("place.editCode")
            }
            if progress.play(data).canRoam {
                Button { router.open(.planFrom(id)) } label: {
                    action(ui("Trip from here"), symbol: "arrow.triangle.turn.up.right.diamond")
                }
                .accessibilityLabel("Plan from here")
                .accessibilityHint("Finds open stops around this place")
                .accessibilityIdentifier("place.plan")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.go)
        .sheet(isPresented: $edit) {
            SafeCodeEditor(data: data, id: id, title: marker.point.displayTitle ?? marker.layer.name, existing: mine)
                .id(progress.activeID)
        }
    }

    private func action(_ title: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.body.weight(.medium)).accessibilityHidden(true)
            Text(title).font(.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct SafeCodeEditor: View {
    let data: GameData
    let id: String
    let title: String
    let existing: String?
    @Environment(ProgressStore.self) private var progress
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).headingFont(26).foregroundStyle(.ink)
                    TextField("4 to 6 digits", text: $value, prompt: Text("4 to 6 digits").foregroundColor(.inkSecondary))
                        .accessibilityIdentifier("place.codeInput")
                        .keyboardType(.numberPad)
                        .focused($focused)
                        .font(.title2.monospacedDigit().weight(.bold))
                        .padding(14).background(.well, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.go)
                        .onChange(of: value) { _, text in
                            let digits = String(text.filter { $0.isASCII && $0.isNumber }.prefix(6))
                            if text != digits { value = digits }
                        }
                    Text("Only for this game safe in “\(progress.activeName)”. Stored in your Leonida save and its backups. Never enter a real PIN.")
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    if existing != nil {
                        Button("Remove my code", role: .destructive) { set(nil) }
                            .frame(minHeight: 44)
                    }
                }
                .padding(Space.margin)
            }
            .pageBackground()
            .navigationTitle("My safe code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { set(value) }
                        .disabled(!Profile.validCode(value) || value == existing)
                        .accessibilityIdentifier("place.saveCode")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.page)
        .onAppear { value = existing ?? ""; focused = true }
    }

    private func set(_ code: String?) {
        progress.undoable(code == nil ? ui("Code removed") : ui("Code saved")) {
            progress.setSafeCode(code, for: id, data: data)
        }
        dismiss()
    }
}
