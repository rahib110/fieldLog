import PhotosUI
import SwiftUI
import UIKit

/// Form to log a single shop visit. Saving writes to the phone immediately; the store syncs it in the background.
struct LogVisitView: View {
    let store: VisitStore
    @Environment(\.dismiss) private var dismiss

    @State private var shopName = ""
    @State private var outcome: VisitOutcome = .orderPlaced
    @State private var note = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var photoPreview: UIImage?
    @State private var isLoadingPhoto = false
    @State private var photoError: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case shopName
        case note
    }

    private var canSave: Bool {
        !shopName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Harbour Cafe", text: $shopName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .shopName)
                        .onSubmit { focusedField = .note }
                        .accessibilityIdentifier("shopNameField")
                } header: {
                    Text("Shop name")
                }

                Section("Outcome") {
                    OutcomeGrid(selection: $outcome)
                        .padding(.vertical, 4)
                }

                Section {
                    TextEditor(text: $note)
                        .frame(minHeight: 88)
                        .accessibilityIdentifier("noteField")
                        .overlay(alignment: .topLeading) {
                            if note.isEmpty {
                                Text("What happened at the shop?")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                } header: {
                    Text("Note (optional)")
                }

                Section {
                    photoPickerRow
                } header: {
                    Text("Shopfront photo (optional)")
                }

                Section {
                    Label(
                        "Saved on this iPhone first. It syncs automatically when there's a connection.",
                        systemImage: "iphone.and.arrow.forward"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log a Visit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelVisitButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                        .accessibilityIdentifier("saveVisitButton")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                        .accessibilityIdentifier("dismissKeyboardButton")
                }
            }
            .onChange(of: pickerItem) { _, newItem in
                loadPhoto(from: newItem)
            }
        }
    }

    @ViewBuilder
    private var photoPickerRow: some View {
        if let preview = photoPreview {
            VStack(alignment: .leading, spacing: 12) {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("photoPreview")

                HStack {
                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        Label("Change photo", systemImage: "photo.on.rectangle")
                            .font(.subheadline.weight(.medium))
                    }
                    .accessibilityIdentifier("changePhotoButton")
                    Spacer()
                    Button("Remove", role: .destructive) {
                        pickerItem = nil
                        photoData = nil
                        photoPreview = nil
                        photoError = nil
                    }
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("removePhotoButton")
                }
            }
            .padding(.vertical, 4)
        } else {
            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                HStack(spacing: 10) {
                    if isLoadingPhoto {
                        ProgressView()
                    } else {
                        Image(systemName: "camera.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(isLoadingPhoto ? "Loading photo…" : "Add a photo of the shop front")
                        .foregroundStyle(.primary)
                }
            }
            .accessibilityIdentifier("addPhotoButton")
        }

        if let message = photoError {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func loadPhoto(from item: PhotosPickerItem?) {
        guard let item else { return }
        isLoadingPhoto = true
        photoError = nil
        Task {
            defer { isLoadingPhoto = false }
            do {
                guard let raw = try await item.loadTransferable(type: Data.self),
                      let prepared = PhotoStore.prepareForUpload(raw),
                      let image = UIImage(data: prepared) else {
                    photoError = "That photo couldn't be loaded. Try another one."
                    return
                }
                photoData = prepared
                photoPreview = image
            } catch {
                photoError = "That photo couldn't be loaded. Try another one."
            }
        }
    }

    private func save() {
        let saved = store.logVisit(
            shopName: shopName,
            outcome: outcome,
            note: note,
            photoData: photoData
        )
        guard saved != nil else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}

/// 2x2 grid of selectable outcome chips.
struct OutcomeGrid: View {
    @Binding var selection: VisitOutcome

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(VisitOutcome.allCases) { outcome in
                let isSelected = outcome == selection
                Button {
                    selection = outcome
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: outcome.systemImage)
                            .font(.subheadline.weight(.semibold))
                        Text(outcome.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(isSelected ? Color.white : outcome.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isSelected ? outcome.solid : outcome.tint.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(outcome.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("outcome-\(outcome.rawValue)")
            }
        }
    }
}
