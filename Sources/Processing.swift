//  Processing.swift
//  Stamping and resizing photos, building the PDF, and the saved PDF files.

import UIKit
import PDFKit
import CoreLocation

// MARK: - Stamp text

enum StampText {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }
    private static let dateOnlyStamp = formatter("yyyy-MM-dd")

    private static let dayOnly = formatter("d MMM yyyy")                // 13 Oct 2026
    private static let clock12 = formatter("h:mm a")
    /// On the photo the hour always has two digits ("03:50 PM").
    private static let clock12Stamp = formatter("hh:mm a")
    private static let clock24 = formatter("HH:mm")

    /// Date and/or time for the stamp, depending on the settings ("2026-10-13  01:05 PM").
    /// Nil when both are off.
    static func dateTime(_ date: Date) -> String? {
        let d = UserDefaults.standard
        var parts: [String] = []
        if d.bool(forKey: Keys.showDate) { parts.append(dateOnlyStamp.string(from: date)) }
        if d.bool(forKey: Keys.showTime) {
            parts.append((d.bool(forKey: Keys.use24Hour) ? clock24 : clock12Stamp).string(from: date))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    /// "26.12345° N  50.55512° E"
    static func coordinates(_ c: CLLocationCoordinate2D) -> String {
        String(format: "%.5f° %@  %.5f° %@",
               abs(c.latitude), c.latitude >= 0 ? "N" : "S",
               abs(c.longitude), c.longitude >= 0 ? "E" : "W")
    }

    /// "SW 225°"
    static func heading(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let value = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let index = Int((value + 22.5) / 45) % 8
        return "\(names[index]) \(Int(value.rounded()) % 360)°"
    }

    /// The note line from Settings (empty when not set).
    static var note: String {
        (UserDefaults.standard.string(forKey: Keys.stampNote) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when at least one stamp line is turned on.
    static var isOn: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: Keys.showDate) || d.bool(forKey: Keys.showTime) || d.bool(forKey: Keys.showLocation)
            || d.bool(forKey: Keys.showCoordinates) || d.bool(forKey: Keys.showHeading)
            || !note.isEmpty
    }

    /// All stamp lines, top to bottom, using the current settings.
    /// Used for the photos, the live camera preview and the Settings preview, so they always match.
    static func lines(date: Date?, place: String?,
                      coordinate: CLLocationCoordinate2D?, heading: Double?) -> [String] {
        let d = UserDefaults.standard
        var lines: [String] = []
        let noteText = StampText.note
        if !noteText.isEmpty { lines.append(noteText) }
        if let date, let stamp = dateTime(date) { lines.append(stamp) }
        if d.bool(forKey: Keys.showLocation), let place, !place.isEmpty { lines.append(place) }
        var extra: [String] = []
        if d.bool(forKey: Keys.showCoordinates), let coordinate { extra.append(coordinates(coordinate)) }
        if d.bool(forKey: Keys.showHeading), let heading { extra.append(StampText.heading(heading)) }
        if !extra.isEmpty { lines.append(extra.joined(separator: "  ·  ")) }
        return lines
    }

    /// "13 Oct 2026 · 2:05 PM – 3:40 PM", or "13 Oct 2026 – 15 Oct 2026" across days.
    static func dateRange(_ dates: [Date]) -> String {
        guard let first = dates.min(), let last = dates.max() else { return "" }
        let clock = UserDefaults.standard.bool(forKey: Keys.use24Hour) ? clock24 : clock12
        if !Calendar.current.isDate(first, inSameDayAs: last) {
            return "\(dayOnly.string(from: first)) – \(dayOnly.string(from: last))"
        }
        let day = dayOnly.string(from: first)
        let start = clock.string(from: first), end = clock.string(from: last)
        return start == end ? "\(day) · \(start)" : "\(day) · \(start) – \(end)"
    }
}

// MARK: - Final look of a saved photo

enum ShotRenderer {
    /// The final image for a saved photo, with the given stamp.
    static func render(_ shot: Shot, lines: [String], style: StampStyle, maxDimension: CGFloat) -> UIImage? {
        guard let original = SessionStore.image(shot.id) else { return nil }
        return ImageProcessor.render(original, lines: lines, style: style, maxDimension: maxDimension)
    }
}

// MARK: - Image processing

enum ImageProcessor {
    /// Resizes the photo and prints the stamp on it.
    static func render(_ image: UIImage, lines: [String], style: StampStyle, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(),
                            height: (size.height * scale).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
            if !lines.isEmpty {
                drawStamp(lines, style: style, canvas: target)
            }
        }
    }

    /// Bold text only (no box), with a soft shadow so it stays readable.
    static func drawStamp(_ lines: [String], style: StampStyle, canvas: CGSize) {
        // Based on the short side, so text is the same size in portrait and landscape.
        let fontSize = min(canvas.width, canvas.height) * style.size

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = style.position.isLeft ? .left : .right
        paragraph.lineSpacing = fontSize * 0.15

        let shadow = NSShadow()
        shadow.shadowColor = style.color.shadowColor
        shadow.shadowBlurRadius = fontSize * 0.2
        shadow.shadowOffset = .zero

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: style.color.uiColor,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]
        let text = NSAttributedString(string: lines.joined(separator: "\n"), attributes: attributes)

        let margin = fontSize * 0.9
        let width = canvas.width - margin * 2
        let drawOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let height = ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                            options: drawOptions, context: nil).height)
        let y = style.position.isTop ? margin : canvas.height - height - margin
        let rect = CGRect(x: margin, y: y, width: width, height: height)

        // Two passes make the shadow strong enough on bright photos.
        text.draw(with: rect, options: drawOptions, context: nil)
        text.draw(with: rect, options: drawOptions, context: nil)
    }
}

// MARK: - PDF

struct PDFPageSource {
    let shot: Shot
    let lines: [String]
}

enum PDFBuilder {
    static let a4 = CGSize(width: 595.2, height: 841.8)
    /// Printed on the cover page of PDFs made with version 2.0 (so name suggestions can skip it).
    static let coverMark = "Made with StampCam"

    /// A finished PDF, and which photos made it in (in page order).
    struct Built {
        let url: URL
        let written: [UUID]
    }

    /// Builds the PDF from the saved photos. The stamp, quality and page size
    /// are applied here, so the latest settings always count.
    /// A photo that can't be read is left out; `written` says which ones made it in.
    static func build(_ pages: [PDFPageSource],
                      style: StampStyle,
                      quality: Quality,
                      pageSize: PageSize,
                      onPage: ((Shot, Data) -> Void)? = nil,
                      progress: @escaping (Int) -> Void) -> Built? {
        guard !pages.isEmpty else { return nil }
        // Named by when the first photo was taken, like "5:17 PM".
        let url = FileStore.newFileURL(takenAt: pages[0].shot.date)
        // Nothing read from the photos goes inside the PDF (see PDFText): it stays on the iPhone.
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: a4))
        var written: [UUID] = []

        do {
            try renderer.writePDF(to: url) { ctx in
                for (index, page) in pages.enumerated() {
                    autoreleasepool {
                        guard let rendered = ShotRenderer.render(page.shot, lines: page.lines,
                                                                 style: style, maxDimension: quality.maxDimension) else { return }
                        // Re-open as JPEG so the PDF stores compressed photos (small file).
                        guard let data = rendered.jpegData(compressionQuality: quality.compression),
                              let image = UIImage(data: data) else { return }
                        onPage?(page.shot, data)      // e.g. also save to Photos

                        let caption: String? = (page.shot.note?.isEmpty == false) ? page.shot.note : nil
                        drawPage(image, caption: caption, pageSize: pageSize, ctx: ctx)
                        written.append(page.shot.id)
                    }
                    progress(index + 1)
                }
            }
        } catch {
            return nil
        }

        guard !written.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        // The first photo's time, shown under the PDF in Your PDFs. Renaming keeps it, and so
        // do adding pages and arranging them (replaceItemAt keeps the original's creation date).
        if let first = pages.first(where: { written.contains($0.shot.id) }) {
            try? FileManager.default.setAttributes([.creationDate: first.shot.date], ofItemAtPath: url.path)
        }
        return Built(url: url, written: written)
    }

    // MARK: Photo pages

    private static let captionFont = UIFont.systemFont(ofSize: 12, weight: .regular)

    private static func captionText(_ caption: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.baseWritingDirection = .natural
        return NSAttributedString(string: caption, attributes: [
            .font: captionFont,
            .foregroundColor: UIColor(white: 0.15, alpha: 1),
            .paragraphStyle: paragraph
        ])
    }

    private static func textHeight(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    private static func drawPage(_ image: UIImage, caption: String?,
                                 pageSize: PageSize, ctx: UIGraphicsPDFRendererContext) {
        let landscape = image.size.width > image.size.height
        switch pageSize {
        case .photo:
            // Page shaped like the photo, with the long side as long as A4.
            // A note adds a white strip under the photo.
            let ratio = a4.height / max(image.size.width, image.size.height)
            let photoRect = CGRect(x: 0, y: 0,
                                   width: (image.size.width * ratio).rounded(),
                                   height: (image.size.height * ratio).rounded())
            var pageRect = photoRect
            var text: NSAttributedString?
            var textHeightValue: CGFloat = 0
            if let caption {
                let t = captionText(caption)
                textHeightValue = textHeight(t, width: photoRect.width - 40)
                pageRect.size.height += textHeightValue + 28
                text = t
            }
            ctx.beginPage(withBounds: pageRect, pageInfo: [:])
            UIColor.white.setFill()
            UIRectFill(pageRect)
            image.draw(in: photoRect)
            if let text {
                text.draw(with: CGRect(x: 20, y: photoRect.maxY + 14, width: photoRect.width - 40, height: textHeightValue),
                          options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        case .a4:
            // Landscape photos get a landscape A4 page.
            let a4Size = landscape ? CGSize(width: a4.height, height: a4.width) : a4
            let page = CGRect(origin: .zero, size: a4Size)
            ctx.beginPage(withBounds: page, pageInfo: [:])
            var area = page.insetBy(dx: 24, dy: 24)
            if let caption {
                let text = captionText(caption)
                let h = textHeight(text, width: area.width - 20)
                area.size.height -= h + 14
                let photo = fit(image.size, in: area)
                image.draw(in: photo)
                text.draw(with: CGRect(x: area.minX + 10, y: photo.maxY + 12, width: area.width - 20, height: h),
                          options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            } else {
                image.draw(in: fit(image.size, in: area))
            }
        }
    }


    private static func fit(_ size: CGSize, in rect: CGRect) -> CGRect {
        let s = min(rect.width / size.width, rect.height / size.height)
        let w = size.width * s
        let h = size.height * s
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}

// MARK: - Saved PDF files

struct PDFFile: Identifiable, Hashable {
    let url: URL
    let date: Date
    let size: Int64
    /// When the first photo was taken (for PDFs made before 4.3: when the PDF was made).
    let takenAt: Date
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

enum FileStore {
    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// A new PDF named by the time of its first photo, 12-hour (like "5:17 PM").
    /// Another PDF from the same minute becomes "5:17 PM 2".
    static func newFileURL(takenAt date: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        let base = f.string(from: date)
        var url = folder.appendingPathComponent("\(base).pdf")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).pdf")
            n += 1
        }
        return url
    }

    static func list() -> [PDFFile] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .creationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                 includingPropertiesForKeys: keys)) ?? []
        return urls
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                let date = values?.contentModificationDate ?? .distantPast
                return PDFFile(url: url,
                               date: date,
                               size: Int64(values?.fileSize ?? 0),
                               takenAt: values?.creationDate ?? date)
            }
            .sorted { $0.date > $1.date }
    }

    /// Adds the pages of `newPDF` to the end of `target`, then removes `newPDF`.
    /// Returns how many pages the PDF had before (nil if it couldn't be added).
    static func append(_ newPDF: URL, to target: URL) -> Int? {
        guard let base = PDFDocument(url: target), let extra = PDFDocument(url: newPDF) else { return nil }
        let basePages = base.pageCount
        for i in 0..<extra.pageCount {
            guard let page = extra.page(at: i)?.copy() as? PDFPage else { continue }
            base.insert(page, at: base.pageCount)
        }
        stripReadText(base)
        let temp = folder.appendingPathComponent(".merge-\(UUID().uuidString).pdf")
        guard base.write(to: temp) else { return nil }
        do {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
            try? FileManager.default.removeItem(at: newPDF)
            PDFText.append(newPDF, to: target, basePages: basePages, addedPages: extra.pageCount)
            return basePages
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return nil
        }
    }

    /// Saves the PDF with its pages in a new order (page numbers from the old file).
    /// Pages left out of [order] are removed.
    static func arrangePages(_ url: URL, order: [Int]) -> Bool {
        guard !order.isEmpty, let source = PDFDocument(url: url) else { return false }
        let result = PDFDocument()     // no hidden text inside: it's kept in the app (PDFText)
        for index in order {
            guard let page = source.page(at: index)?.copy() as? PDFPage else { return false }
            result.insert(page, at: result.pageCount)
        }
        let temp = folder.appendingPathComponent(".arrange-\(UUID().uuidString).pdf")
        guard result.write(to: temp) else { return false }
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
            PDFText.arrange(url, order: order)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
    }

    /// 3.9–4.0 kept the text read from the photos inside the PDF (keywords and subject).
    /// It now stays in the app only, so it's removed from PDFs that still have it.
    private static func stripReadText(_ document: PDFDocument) {
        guard var attributes = document.documentAttributes else { return }
        attributes[PDFDocumentAttribute.keywordsAttribute] = nil
        attributes[PDFDocumentAttribute.subjectAttribute] = nil
        document.documentAttributes = attributes
    }

    /// Once: removes the hidden text from PDFs made with 3.9–4.0. Keeps each file's date.
    /// Returns true when every PDF is clean.
    @discardableResult
    static func removeHiddenTextFromOldPDFs() -> Bool {
        var allClean = true
        for file in list() {
            guard let document = PDFDocument(url: file.url),
                  let attributes = document.documentAttributes,
                  attributes[PDFDocumentAttribute.keywordsAttribute] != nil
                    || attributes[PDFDocumentAttribute.subjectAttribute] != nil else { continue }
            stripReadText(document)
            let temp = folder.appendingPathComponent(".clean-\(UUID().uuidString).pdf")
            guard document.write(to: temp) else { allClean = false; continue }
            if (try? FileManager.default.replaceItemAt(file.url, withItemAt: temp)) != nil {
                try? FileManager.default.setAttributes([.modificationDate: file.date], ofItemAtPath: file.url.path)
            } else {
                try? FileManager.default.removeItem(at: temp)
                allClean = false
            }
        }
        return allClean
    }

    static func delete(_ file: PDFFile) {
        try? FileManager.default.removeItem(at: file.url)
        PDFText.delete(for: file.url)
        VisitStore.delete(for: file.url)
    }

    /// A name phones, computers and websites accept: no characters that can't be in a file
    /// name, and no dots (some websites refuse "5.17 PM.pdf"). Arabic and other letters are
    /// kept in their standard form (NFC), so they read the same on every computer.
    static func sanitize(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\*?\"<>|.")
            .union(.newlines)
            .union(.controlCharacters)
        let cleaned = name
            .precomposedStringWithCanonicalMapping
            .components(separatedBy: bad)
            .joined(separator: " ")
            .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(cleaned.prefix(80))
    }

    /// Older PDFs were named like "5.17 PM", and some websites refuse a file with a dot in its
    /// name. Times become "5:17 PM"; any other dot becomes a space. Runs at every launch, so
    /// files copied in through the Files app are fixed too.
    static func removeDotsFromNames() {
        for file in list() where file.name.contains(".") {
            let name = file.name.replacingOccurrences(of: "^(\\d{1,2})\\.(\\d{2} [AP]M)",
                                                      with: "$1:$2",
                                                      options: .regularExpression)
            _ = rename(file.url, to: name)
        }
    }


    /// Renames a PDF. Returns the new URL, or nil if the name is empty or the move fails.
    static func rename(_ url: URL, to rawName: String) -> URL? {
        let name = sanitize(rawName)
        guard !name.isEmpty else { return nil }
        if name == url.deletingPathExtension().lastPathComponent { return url }

        var target = folder.appendingPathComponent(name).appendingPathExtension("pdf")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(n)").appendingPathExtension("pdf")
            n += 1
        }
        do {
            try FileManager.default.moveItem(at: url, to: target)
            PDFText.move(from: url, to: target)
            VisitStore.move(from: url, to: target)
            return target
        } catch {
            return nil
        }
    }
}
