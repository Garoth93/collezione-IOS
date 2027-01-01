import UIKit
import ImageIO
import CollezioneCore

/// A4 list with the covers, grouped by category. Always on white, to print.
enum ExtractPDF {
    static func make(_ groups: [ExtractGroup], summary: String, covers: Bool, date: Date = Date()) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842), side: CGFloat = 40, bottom = page.height - 48
        let width = page.width - side * 2, ink = UIColor(white: 0.12, alpha: 1), soft = UIColor(white: 0.4, alpha: 1)
        func font(_ size: CGFloat, _ w: UIFont.Weight) -> UIFont { .systemFont(ofSize: size, weight: w) }
        func text(_ s: String, _ f: UIFont, _ c: UIColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c]) }
        func height(_ s: NSAttributedString, _ w: CGFloat) -> CGFloat {
            s.length == 0 ? 0 : s.boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin], context: nil).height.rounded(.up)
        }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Collezione", kCGPDFContextCreator as String: "Collezione"]
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { ctx in
            var y: CGFloat = 0, number = 0
            func newPage() {
                ctx.beginPage()
                number += 1
                y = side
                let n = text("\(number)", font(9, .regular), soft)
                n.draw(at: CGPoint(x: page.midX - n.size().width / 2, y: page.height - 32))
            }
            func heading(_ g: ExtractGroup, again: Bool) {
                let accent = UIColor(Tones(hex: g.color, dark: false).accent)
                accent.setFill()
                UIBezierPath(roundedRect: CGRect(x: side, y: y + 2, width: 6, height: 18), cornerRadius: 3).fill()
                text(again ? "\(g.name) (segue)" : "\(g.name) · \(g.pieces)", font(15, .bold), ink).draw(at: CGPoint(x: side + 14, y: y + 1))
                y += 30
            }
            newPage()
            text("Collezione", font(28, .heavy), ink).draw(at: CGPoint(x: side, y: y))
            y += 36
            text("\(Fmt.day(date)) · \(summary)", font(11, .regular), soft).draw(at: CGPoint(x: side, y: y))
            y += 30
            let image = CGSize(width: 36, height: 50), x = side + (covers ? image.width + 12 : 0), room = width - (x - side)
            for g in groups {
                if y + 30 + image.height > bottom { newPage() }
                heading(g, again: false)
                for l in g.lines {
                    autoreleasepool {
                        let t = text(l.title, font(11.5, .semibold), ink), d = text(l.details, font(9.5, .regular), soft)
                        let th = height(t, room), dh = height(d, room)
                        let row = min(max(th + (dh > 0 ? dh + 2 : 0), covers ? image.height : 0), bottom - side - 40)
                        if y + row > bottom { newPage(); heading(g, again: true) }
                        if covers {
                            let box = CGRect(origin: CGPoint(x: side, y: y), size: image)
                            if let p = l.photo.flatMap(thumbnail) {
                                let k = min(box.width / p.size.width, box.height / p.size.height), s = CGSize(width: p.size.width * k, height: p.size.height * k)
                                p.draw(in: CGRect(x: box.midX - s.width / 2, y: box.midY - s.height / 2, width: s.width, height: s.height))
                            } else {
                                UIColor(Tones(hex: g.color, dark: false).container).setFill()
                                UIBezierPath(roundedRect: box, cornerRadius: 5).fill()
                            }
                        }
                        t.draw(with: CGRect(x: x, y: y, width: room, height: min(th, row)), options: [.usesLineFragmentOrigin], context: nil)
                        if dh > 0, row > th + 2 { d.draw(with: CGRect(x: x, y: y + th + 2, width: room, height: row - th - 2), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil) }
                        y += row + 5
                        UIColor(white: 0.88, alpha: 1).setFill()
                        ctx.fill(CGRect(x: x, y: y, width: room, height: 0.5))
                        y += 6
                    }
                }
                y += 12
            }
        }
    }

    /// Small JPEG: the PDF keeps it compressed.
    private static func thumbnail(_ name: String) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(AppFiles.photo(name) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 220] as CFDictionary),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8) else { return nil }
        return UIImage(data: jpeg)
    }
}
