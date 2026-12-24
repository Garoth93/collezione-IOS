import SwiftUI
import PhotosUI
import UIKit
import ImageIO

/// Thumbnails decoded off the main thread, at the size needed.
final class Thumbnails: @unchecked Sendable {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.totalCostLimit = 120 * 1024 * 1024 }

    private func key(_ name: String, _ side: Int) -> NSString { "\(name)|\(side)" as NSString }
    func cached(_ name: String, side: Int) -> UIImage? { cache.object(forKey: key(name, side)) }

    func load(_ name: String, side: Int) async -> UIImage? {
        if let i = cached(name, side: side) { return i }
        return await Task.detached(priority: .userInitiated) { [self] () -> UIImage? in
            guard let src = CGImageSourceCreateWithURL(AppFiles.photo(name) as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side
                  ] as CFDictionary) else { return nil }
            let img = UIImage(cgImage: cg)
            cache.setObject(img, forKey: key(name, side), cost: cg.width * cg.height * 4)
            return img
        }.value
    }
}

/// Photo of a piece from disk.
struct StoredPhoto: View {
    let name: String
    /// Longest side in pixels.
    var side = 600
    var fill = true
    @State private var image: UIImage?

    var body: some View {
        let shown = image ?? Thumbnails.shared.cached(name, side: side)
        ZStack {
            Color.clear
            if let shown {
                Image(uiImage: shown).resizable().aspectRatio(contentMode: fill && Self.fills(shown) ? .fill : .fit)
            }
        }
        .task(id: name) { image = await Thumbnails.shared.load(name, side: side) }
    }

    /// Book-like covers fill the card; square boxes and wide photos are shown whole.
    static func fills(_ i: UIImage) -> Bool {
        let r = i.size.width / max(1, i.size.height)
        return r > 0.58 && r < 0.86
    }
}

/// Image from an online source.
struct RemoteCover: View {
    @Environment(\.m3) private var m3
    let url: String?

    var body: some View {
        AsyncImage(url: url.flatMap { URL(string: $0.replacingOccurrences(of: "http://", with: "https://")) }) { p in
            if let i = p.image { i.resizable().aspectRatio(contentMode: .fit) } else {
                Image(systemName: "photo").font(.title3).foregroundStyle(m3.outline)
            }
        }
    }
}

/// Photos of a piece: library, camera, order (the first is the cover), remove.
struct PhotosEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3
    @Binding var names: [String]
    @State private var picked: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var loading = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(names.enumerated()), id: \.element) { i, n in
                    Menu {
                        if i > 0 {
                            Button("Usa come copertina", systemImage: "star") {
                                names.removeAll { $0 == n }
                                names.insert(n, at: 0)
                            }
                        }
                        Button("Togli", systemImage: "trash", role: .destructive) { names.removeAll { $0 == n } }
                    } label: {
                        StoredPhoto(name: n, side: 400)
                            .frame(width: 104, height: 146)
                            .background(m3.surfaceContainerHighest)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(alignment: .bottomLeading) {
                                if i == 0 { TagLabel(text: "Copertina", icon: nil, tones: m3.primaryTones).padding(6) }
                            }
                    }
                    .accessibilityLabel(i == 0 ? "Copertina" : "Foto \(i + 1)")
                }
                VStack(spacing: 8) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { tile("camera.fill", "Scatta") }
                    }
                    PhotosPicker(selection: $picked, maxSelectionCount: 10, matching: .images) { tile("photo.on.rectangle", "Libreria") }
                }
                if loading { ExpressiveLoader(size: 30) }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            loading = true
            Task {
                for i in items {
                    if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d), let n = model.savePhoto(img) { names.append(n) }
                }
                picked = []
                loading = false
            }
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { img in
                if let img, let n = model.savePhoto(img) { names.append(n) }
                camera = false
            }
            .ignoresSafeArea()
        }
    }

    private func tile(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold))
            Text(text).font(.m3LabelMedium)
        }
        .foregroundStyle(m3.onSecondaryContainer)
        .frame(width: 104, height: 69)
        .background(m3.secondaryContainer, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// UIImagePickerController with the camera.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

/// Full screen photos with pinch to zoom.
struct PhotoViewer: View {
    let names: [String]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(names.enumerated()), id: \.element) { i, n in
                    StoredPhoto(name: n, side: 1600, fill: false)
                        .scaleEffect(i == index ? zoom : 1)
                        .gesture(MagnifyGesture().onChanged { zoom = max(1, $0.magnification) }.onEnded { _ in withAnimation(.m3Spatial) { zoom = 1 } })
                        .tag(i)
                }
            }
            .tabViewStyle(.page)
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                .glassEffect(.regular.interactive(), in: Circle())
                .foregroundStyle(.white)
                .padding()
                .accessibilityLabel("Chiudi")
        }
    }
}
