import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Converts a Tray file with macOS frameworks only (ImageIO, AVFoundation, AppKit text). The result goes to
/// Notchly's data folder and back into the Tray, so no new folder access is needed; drag it out from there.
enum FileConverter {
    enum Format: String, CaseIterable, Identifiable {
        case png, jpeg, heic, pdf, mp4, m4a, txt
        var id: String { rawValue }
        var title: String {
            switch self {
            case .png: "PNG"; case .jpeg: "JPEG"; case .heic: "HEIC"; case .pdf: "PDF"
            case .mp4: "MP4 Video"; case .m4a: "M4A Audio"; case .txt: "Plain Text"
            }
        }
        var type: UTType {
            switch self {
            case .png: .png; case .jpeg: .jpeg; case .heic: .heic; case .pdf: .pdf
            case .mp4: .mpeg4Movie; case .m4a: .mpeg4Audio; case .txt: .plainText
            }
        }
        var fileExtension: String { type.preferredFilenameExtension ?? rawValue }
    }

    struct Failure: Error { let message: String }

    /// Formats this file can become (never its own format).
    static func targets(for url: URL) -> [Format] {
        guard let t = UTType(filenameExtension: url.pathExtension.lowercased()) else { return [] }
        let out: [Format]
        if t.conforms(to: .image) { out = [.png, .jpeg, .heic, .pdf] }
        else if t.conforms(to: .movie) || t.conforms(to: .video) { out = [.mp4, .m4a] }
        else if t.conforms(to: .audio) { out = [.m4a] }
        else if textType(for: url) != nil { out = [.txt, .pdf] }
        else { out = [] }
        return out.filter { !t.conforms(to: $0.type) }
    }

    /// The document type for a text input, from its extension only. HTML and web archives are not accepted: their
    /// importer can load linked resources. nil: not a text input Notchly converts.
    static func textType(for url: URL) -> NSAttributedString.DocumentType? {
        switch url.pathExtension.lowercased() {
        case "txt", "text": .plain
        case "rtf": .rtf
        case "rtfd": .rtfd
        case "docx": .officeOpenXML
        case "doc": .docFormat
        case "odt": .openDocument
        default: nil
        }
    }

    /// The one loader for every text conversion. The type is always explicit, so the system never detects HTML in a
    /// file (a ".txt" that holds HTML stays plain text) and never picks an importer that loads remote content.
    @MainActor
    static func loadText(_ url: URL) throws -> NSAttributedString {
        guard let type = textType(for: url) else { throw Failure(message: "Notchly does not convert this kind of document") }
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: type]
        if type == .plain { options[.characterEncoding] = String.Encoding.utf8.rawValue }
        do { return try NSAttributedString(url: url, options: options, documentAttributes: nil) }
        catch { throw Failure(message: "Notchly cannot read this document") }
    }

    static var outputFolder: URL { DataFile.folder.appendingPathComponent("Converted", isDirectory: true) }

    /// A name in `folder` that does not exist yet: "photo.jpg", then "photo 2.jpg", …
    static func freeName(_ base: String, _ ext: String, in folder: URL) -> URL {
        var n = 1
        while true {
            let u = folder.appendingPathComponent(n == 1 ? "\(base).\(ext)" : "\(base) \(n).\(ext)")
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }

    @MainActor
    static func convert(_ url: URL, to format: Format, into folder: URL = outputFolder) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let out = freeName(url.deletingPathExtension().lastPathComponent, format.fileExtension, in: folder)
        switch format {
        case .png, .jpeg, .heic: try image(url, to: out, type: format.type)
        case .pdf:
            if UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .image) == true { try imagePDF(url, to: out) }
            else { try textPDF(url, to: out) }
        case .txt:
            let text = try loadText(url).string
            try text.write(to: out, atomically: true, encoding: .utf8)
        case .mp4, .m4a: try await media(url, to: out, format: format)
        }
        return out
    }

    private static func image(_ url: URL, to out: URL, type: UTType) throws {
        guard let data = try? Data(contentsOf: url), UntrustedImage.isAcceptable(data),
              let src = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let dst = CGImageDestinationCreateWithURL(out as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure(message: "Notchly cannot read this image")
        }
        CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw Failure(message: "The \(type.preferredFilenameExtension ?? "") file could not be written") }
    }

    private static func imagePDF(_ url: URL, to out: URL) throws {
        guard let data = try? Data(contentsOf: url), UntrustedImage.isAcceptable(data),
              let src = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw Failure(message: "Notchly cannot read this image")
        }
        var box = CGRect(x: 0, y: 0, width: img.width, height: img.height)
        guard let ctx = CGContext(out as CFURL, mediaBox: &box, nil) else { throw Failure(message: "The PDF could not be written") }
        ctx.beginPDFPage(nil); ctx.draw(img, in: box); ctx.endPDFPage(); ctx.closePDF()
    }

    @MainActor
    private static func textPDF(_ url: URL, to out: URL) throws {
        let text = try loadText(url)
        // US Letter width with 1 inch margins; the page grows with the text (one long page).
        let view = NSTextView(frame: CGRect(x: 0, y: 0, width: 612, height: 792))
        view.textContainerInset = NSSize(width: 72, height: 72)
        view.textStorage?.setAttributedString(text)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let used = view.layoutManager?.usedRect(for: view.textContainer!) ?? .zero
        view.frame.size.height = max(792, used.height + 144)
        try view.dataWithPDF(inside: view.bounds).write(to: out)
    }

    private static func media(_ url: URL, to out: URL, format: Format) async throws {
        let asset = AVURLAsset(url: url)
        let preset = format == .m4a ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw Failure(message: "This file cannot be converted") }
        session.outputURL = out
        session.outputFileType = format == .m4a ? .m4a : .mp4
        await session.export()
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: out)
            throw Failure(message: session.error?.localizedDescription ?? "The conversion did not finish")
        }
    }

    /// Converts and puts the result in the Tray; a failure is said in an alert.
    @MainActor
    static func convertIntoTray(_ url: URL, to format: Format) {
        Task { @MainActor in
            do { TrayStore.shared.add([try await convert(url, to: format)]) }
            catch {
                let a = NSAlert()
                a.messageText = "Could not convert \(url.lastPathComponent)"
                a.informativeText = (error as? Failure)?.message ?? error.localizedDescription
                a.runModal()
            }
        }
    }

    /// Image and text conversions in a temporary folder (video needs a real movie file, so it is not covered here).
    @MainActor
    static func selfTest() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchly-convert-\(getpid())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("dot.png")
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try! rep.representation(using: .png, properties: [:])!.write(to: png)
        precondition(targets(for: png) == [.jpeg, .heic, .pdf])
        precondition(targets(for: URL(fileURLWithPath: "/a/clip.mov")) == [.mp4, .m4a])
        precondition(targets(for: URL(fileURLWithPath: "/a/notes.rtf")) == [.txt, .pdf] && targets(for: URL(fileURLWithPath: "/a/x.zip")).isEmpty)
        for f in [Format.jpeg, .heic, .pdf] {
            let out = try! await convert(png, to: f, into: dir)
            let type = CGImageSourceCreateWithURL(out as CFURL, nil).flatMap { CGImageSourceGetType($0) as String? }
            precondition(f == .pdf ? (try! Data(contentsOf: out)).starts(with: Data("%PDF".utf8)) : type == f.type.identifier, "convert to \(f)")
        }
        let rtf = dir.appendingPathComponent("notes.rtf")
        try! NSAttributedString(string: "Hello notch").rtf(from: NSRange(location: 0, length: 11), documentAttributes: [:])!.write(to: rtf)
        let txt = try! await convert(rtf, to: .txt, into: dir)
        precondition((try? String(contentsOf: txt, encoding: .utf8)) == "Hello notch")
        let pdf = try! await convert(rtf, to: .pdf, into: dir)
        precondition((try! Data(contentsOf: pdf)).starts(with: Data("%PDF".utf8)))
        precondition(freeName("notes", "txt", in: dir).lastPathComponent == "notes 2.txt")
        await remoteContentTest(dir)
    }

    /// A document that links to a server must not make Notchly contact it. A listener on 127.0.0.1 (temporary port)
    /// counts requests while HTML with an image and a stylesheet at that address, named .txt, .rtf and .html, goes
    /// through every text path.
    @MainActor
    static func remoteContentTest(_ dir: URL) async {
        final class Hits: @unchecked Sendable { var n = 0; let lock = NSLock() }
        let hits = Hits()
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1"); addr.sin_port = 0
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        precondition(listen(fd, 8) == 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        let port = Int(UInt16(bigEndian: addr.sin_port))
        Thread.detachNewThread {
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { return }
                hits.lock.withLock { hits.n += 1 }
                close(c)
            }
        }
        defer { close(fd) }
        let html = "<html><head><link rel=\"stylesheet\" href=\"http://127.0.0.1:\(port)/s.css\"></head><body><p>Hi</p><img src=\"http://127.0.0.1:\(port)/i.png\"></body></html>"
        for ext in ["txt", "rtf", "html"] {
            let f = dir.appendingPathComponent("linked.\(ext)")
            try! html.write(to: f, atomically: true, encoding: .utf8)
            for format in [Format.txt, .pdf] { _ = try? await convert(f, to: format, into: dir) }
        }
        // A .txt holding HTML stays plain text; HTML is not a convertible input.
        precondition(try! loadText(dir.appendingPathComponent("linked.txt")).string.hasPrefix("<html>"))
        precondition(targets(for: dir.appendingPathComponent("linked.html")).isEmpty && (try? loadText(dir.appendingPathComponent("linked.html"))) == nil)
        try? await Task.sleep(for: .seconds(1.5))
        let n = hits.lock.withLock { hits.n }
        print("converter remote-content test: \(n) requests to 127.0.0.1:\(port)")
        precondition(n == 0, "a document made Notchly contact a server")
    }
}
