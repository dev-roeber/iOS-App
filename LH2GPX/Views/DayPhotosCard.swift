import Photos
import SwiftUI

/// Fotos des Tages aus der Mediathek, als Streifen mit Vollbild-Ansicht.
struct DayPhotosCard: View {
    let photos: [PhotoService.Photo]
    let onAccessGranted: () -> Void
    @State private var selected: PhotoService.Photo?
    @State private var status = PhotoService.status

    var body: some View {
        if PhotoService.isEnabled {
            switch status {
            case .notDetermined:
                Button {
                    Task {
                        _ = await PhotoService.requestAccess()
                        status = PhotoService.status
                        onAccessGranted()
                    }
                } label: {
                    Label("Fotos dieses Tages zeigen", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            case .authorized, .limited:
                if !photos.isEmpty { strip }
            default:
                EmptyView()
            }
        }
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label("Fotos (\(photos.count))", systemImage: "photo.on.rectangle")
                .font(.display(.subheadline))
                .foregroundStyle(Theme.ink2)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.s) {
                    ForEach(photos) { photo in
                        Button {
                            selected = photo
                        } label: {
                            PhotoThumbnail(id: photo.id, size: CGSize(width: 96, height: 96))
                                .frame(width: 96, height: 96)
                                .clipShape(.rect(cornerRadius: Theme.Radius.control))
                                .overlay(alignment: .bottomTrailing) {
                                    if photo.coordinate != nil {
                                        Image(systemName: "mappin.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white, Theme.accent)
                                            .padding(4)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(photo.date.map { "Foto \($0.formatted(date: .omitted, time: .shortened))" } ?? "Foto"))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .fullScreenCover(item: $selected) { photo in
            PhotoViewer(photo: photo)
        }
    }
}

private struct PhotoThumbnail: View {
    let id: String
    let size: CGSize
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.surface2
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: "\(id)-\(displayScale)") {
            image = await PhotoService.image(for: id, size: size, scale: displayScale)
        }
    }
}

private struct PhotoViewer: View {
    let photo: PhotoService.Photo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .close) { dismiss() }
                }
                if let date = photo.date {
                    ToolbarItem(placement: .principal) {
                        Text(date.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .task(id: displayScale) {
            image = await PhotoService.image(for: photo.id, size: CGSize(width: 1200, height: 1200), scale: displayScale, contentMode: .aspectFit)
        }
    }
}
