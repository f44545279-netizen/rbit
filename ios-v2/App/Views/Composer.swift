import PhotosUI
import SwiftUI
import UIKit

/// A photo picked for the next message: JPEG bytes ready to send, plus a small preview.
struct OutgoingImage: Identifiable {
    let id = UUID()
    var mime: String
    var data: Data
    var preview: UIImage
}

enum ImagePrep {
    /// Longest side in pixels; keeps each JPEG well under the 5 MB limit of the computer.
    static let maxSide: CGFloat = 2048
    static let jpegQuality: CGFloat = 0.8

    /// Downscales a picked photo and encodes it as JPEG. Nil when the data is not an image.
    static func prepare(_ raw: Data) -> OutgoingImage? {
        guard let source = UIImage(data: raw), source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(source.size.width, source.size.height))
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: jpegQuality) else { return nil }
        return OutgoingImage(mime: "image/jpeg", data: jpeg, preview: resized)
    }
}

// MARK: composer

/// The main action of every screen: text, photos, and visible chips for model, effort and mode.
struct Composer: View {
    static let maxImages = 8

    @EnvironmentObject private var model: AppModel
    @ObservedObject var settings: AppSettings
    var placeholder: String
    var isRunning: Bool = false
    var onSend: (String, [OutgoingImage]) -> Void
    var onStop: () -> Void = {}

    @State private var text = ""
    @State private var images: [OutgoingImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !images.isEmpty { thumbnails }

            TextField(placeholder, text: $text, axis: .vertical)
                .font(.rbBodyLarge)
                .foregroundStyle(RB.text)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 4)
                .submitLabel(.send)

            controls
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(RB.raised)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(RB.hairlineStrong, lineWidth: 1)
                )
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .background(alignment: .top) {
            // Content fades out under the composer instead of being cut.
            LinearGradient(colors: [RB.bg.opacity(0), RB.bg], startPoint: .top, endPoint: .center)
                .padding(.top, -28)
                .allowsHitTesting(false)
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await load(items) }
        }
    }

    // MARK: controls

    private var controls: some View {
        HStack(spacing: 8) {
            photoButton
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    modelMenu
                    effortMenu
                    agentMenu
                    if let branch = model.branch {
                        Chip(icon: "arrow.triangle.branch", title: branch)
                    }
                }
            }
            sendButton
        }
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty
    }

    @ViewBuilder private var sendButton: some View {
        if isRunning && !canSend {
            Button(action: onStop) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RB.onPrimary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(RB.primary))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Остановить")
        } else {
            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(RB.onPrimary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(canSend ? RB.primary : RB.text3))
            }
            .buttonStyle(.plain)
            .disabled(!canSend || isRunning)
            .accessibilityLabel("Отправить")
        }
    }

    private func submit() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = images
        text = ""
        images = []
        onSend(value, attached)
    }

    // MARK: photos

    private var photoButton: some View {
        PhotosPicker(selection: $pickerItems, maxSelectionCount: Composer.maxImages, matching: .images) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(RB.text)
                .frame(width: 36, height: 36)
                .background(Circle().fill(RB.fill))
        }
        .disabled(images.count >= Composer.maxImages)
        .accessibilityLabel("Добавить фото")
    }

    private var thumbnails: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(images) { image in
                    thumbnail(image)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
        }
    }

    private func thumbnail(_ image: OutgoingImage) -> some View {
        Image(uiImage: image.preview)
            .resizable()
            .scaledToFill()
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button {
                    images.removeAll { $0.id == image.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .offset(x: 7, y: -7)
                .accessibilityLabel("Убрать фото")
            }
    }

    /// Turns picked photos into sendable JPEGs off the main thread, then clears the picker.
    private func load(_ items: [PhotosPickerItem]) async {
        var added: [OutgoingImage] = []
        for item in items {
            guard let raw = try? await item.loadTransferable(type: Data.self) else { continue }
            if let image = await Task.detached(priority: .userInitiated, operation: { ImagePrep.prepare(raw) }).value {
                added.append(image)
            }
        }
        pickerItems = []
        images = Array((images + added).prefix(Composer.maxImages))
    }

    // MARK: chips

    private var modelMenu: some View {
        Menu {
            Picker("Модель", selection: $settings.model) {
                Text("Как на компьютере").tag("")
                ForEach(model.models) { entry in
                    Text(entry.label).tag(entry.id)
                }
            }
        } label: {
            Chip(icon: "cpu", title: modelTitle, chevron: true)
        }
    }

    private var modelTitle: String {
        model.models.first { $0.id == settings.model }?.label ?? "Модель"
    }

    private var effortMenu: some View {
        Menu {
            Picker("Усилие", selection: $settings.effort) {
                Text("Как на компьютере").tag("")
                ForEach(model.status?.efforts ?? ["auto", "low", "medium", "high"], id: \.self) { value in
                    Text(EffortLabel.text(value)).tag(value)
                }
            }
        } label: {
            Chip(icon: "gauge.with.dots.needle.50percent", title: effortTitle, chevron: true)
        }
    }

    private var effortTitle: String {
        settings.effort.isEmpty ? "Усилие" : EffortLabel.text(settings.effort)
    }

    private var agentMenu: some View {
        Menu {
            Picker("Режим", selection: $settings.agent) {
                ForEach(model.agents) { agent in
                    Text(agent.label).tag(agent.name)
                }
            }
        } label: {
            Chip(icon: nil, title: model.currentAgent.label, chevron: true)
        }
    }
}
