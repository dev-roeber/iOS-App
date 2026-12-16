import Photos
import LH2GPXCore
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
                        .buttonStyle(MotionPressStyle())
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
    @Environment(\.motionPolicy) private var motion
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
                    .transition(.opacity)
            }
        }
        .task(id: "\(id)-\(displayScale)") {
            image = nil
            let loaded = await PhotoService.image(for: id, size: size, scale: displayScale)
            guard !Task.isCancelled else { return }
            withAnimation(motion.animation(.content)) { image = loaded }
        }
    }
}

private struct PhotoViewer: View {
    @Environment(\.motionPolicy) private var motion
    let photo: PhotoService.Photo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var finishedLoading = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .transition(.opacity)
                } else if finishedLoading {
                    Label("Foto nicht verfügbar", systemImage: "photo")
                        .foregroundStyle(.white)
                } else {
                    MotionLoadingLabel(title: "Foto wird geladen …")
                        .padding(Theme.Spacing.m)
                        .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.control))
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
            finishedLoading = false
            let loaded = await PhotoService.image(for: photo.id, size: CGSize(width: 1200, height: 1200), scale: displayScale, contentMode: .aspectFit)
            guard !Task.isCancelled else { return }
            withAnimation(motion.animation(.content)) { image = loaded; finishedLoading = true }
        }
    }
}
