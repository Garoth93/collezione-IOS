import UIKit
import ImageIO
import Vision
import CoreImage
import CollezioneCore

/// Cuts the covers out of the user's photos, on the phone. The AI only says
/// about where a piece is; its real edges are looked for around there, and
/// the cover is straightened when they are found.
enum CoverCropper {
    struct Job: Sendable {
        var row: UUID
        /// From 1.
        var photo: Int
        var box: CropBox
    }

    struct Output: @unchecked Sendable {
        var crops: [UUID: UIImage] = [:]
        var thumbs: [UIImage] = []
    }

    static func run(_ photos: [Data], _ jobs: [Job]) async -> Output {
        let work = Task.detached(priority: .userInitiated) { () -> Output in
            var out = Output()
            let context = CIContext()
            for (i, d) in photos.enumerated() {
                if Task.isCancelled { break }
                // One photo decoded at a time: they are large.
                autoreleasepool {
                    let src = CGImageSourceCreateWithData(d as CFData, nil)
                    out.thumbs.append(src.flatMap { decode($0, 200) }.map { UIImage(cgImage: $0) } ?? UIImage())
                    let mine = jobs.filter { $0.photo == i + 1 }
                    guard !mine.isEmpty, let photo = src.flatMap({ decode($0, 5000) }) else { return }
                    for j in mine { if let c = cut(photo, j.box, context) { out.crops[j.row] = c } }
                }
            }
            return out
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    /// Upright, as the AI saw it.
    private static func decode(_ s: CGImageSource, _ side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                   kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func piece(_ photo: CGImage, _ b: CropBox) -> CGImage? {
        let w = Double(photo.width), h = Double(photo.height)
        return photo.cropping(to: CGRect(x: b.x * w, y: b.y * h, width: b.width * w, height: b.height * h).integral)
    }

    private static func cut(_ photo: CGImage, _ box: CropBox, _ context: CIContext) -> UIImage? {
        let area = box.expanded(by: 0.15)
        let found = piece(photo, area).flatMap { straightened($0, box: box, in: area, context) }
        guard let c = found ?? piece(photo, box.expanded(by: 0.01)),
              min(c.width, c.height) >= 120 else { return nil } // too small: the online cover is better
        // Own bitmap, or every cover would keep the whole photo in memory.
        return UIImage(cgImage: c).redrawn(maxSide: 1600)
    }

    private static func straightened(_ image: CGImage, box: CropBox, in area: CropBox, _ context: CIContext) -> CGImage? {
        let r = VNDetectRectanglesRequest()
        r.minimumAspectRatio = 0.3
        r.maximumAspectRatio = 1
        r.minimumSize = 0.4
        r.minimumConfidence = 0.5
        r.quadratureTolerance = 20
        r.maximumObservations = 8
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([r])
        // The rectangle that is the box of the AI, not a frame inside the cover or the table.
        let best = (r.results ?? []).map { o -> (VNRectangleObservation, Double) in
            let b = o.boundingBox // origin at the bottom left
            let found = CropBox(x: area.x + b.minX * area.width, y: area.y + (1 - b.maxY) * area.height, width: b.width * area.width, height: b.height * area.height)
            return (o, found.overlap(box))
        }.max { $0.1 < $1.1 }
        guard let best, best.1 >= 0.7 else { return nil }
        let q = best.0, w = Double(image.width), h = Double(image.height)
        func at(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: p.y * h) }
        let out = CIImage(cgImage: image).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": at(q.topLeft), "inputTopRight": at(q.topRight), "inputBottomLeft": at(q.bottomLeft), "inputBottomRight": at(q.bottomRight)])
        guard !out.extent.isInfinite, out.extent.width > 1, out.extent.height > 1 else { return nil }
        return context.createCGImage(out, from: out.extent)
    }
}

extension UIImage {
    fileprivate func redrawn(maxSide: CGFloat) -> UIImage {
        let k = min(1, maxSide / max(size.width, size.height)), target = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: target, format: f).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }

    /// Quarter turn clockwise.
    func turnedRight() -> UIImage {
        guard let cg = cgImage else { return self }
        return UIImage(cgImage: cg, scale: 1, orientation: .right).redrawn(maxSide: .greatestFiniteMagnitude)
    }
}
