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
        // public.mpeg-4-audio prefers "mp4"; an audio-only file must say ".m4a".
        var fileExtension: String { self == .m4a ? "m4a" : type.preferredFilenameExtension ?? rawValue }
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

    private static func media(_ url: URL, to out: URL, format: Format, onStart: (@Sendable () -> Void)? = nil) async throws {
        let asset = AVURLAsset(url: url)
        let preset = format == .m4a ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw Failure(message: "This file cannot be converted") }
        // Each export owns its staging file. A failed concurrent export must never delete another result.
        let staging = out.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).\(out.pathExtension)")
        defer { try? FileManager.default.removeItem(at: staging) }
        session.outputURL = staging
        session.outputFileType = format == .m4a ? .m4a : .mp4
        nonisolated(unsafe) let s = session
        try Task.checkCancellation()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                s.exportAsynchronously { continuation.resume() }
                // A cancellation that arrived before the session started is handled here.
                if Task.isCancelled { s.cancelExport() }
                onStart?()
            }
        } onCancel: {
            if s.status == .waiting || s.status == .exporting { s.cancelExport() }
        }
        try Task.checkCancellation()
        guard session.status == .completed else {
            throw Failure(message: session.error?.localizedDescription ?? "The conversion did not finish")
        }
        try FileManager.default.moveItem(at: staging, to: out)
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

    /// Image, text and generated movie conversions in a temporary folder.
    @MainActor
    static func selfTest() async {
        selfTestRan()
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
        await videoTest(dir)
    }

    /// Movies made with AVAssetWriter: each target format, no audio track, a cancelled conversion, a damaged file.
    /// Results are opened with AVFoundation.
    @MainActor
    static func videoTest(_ dir: URL) async {
        let withAudio = dir.appendingPathComponent("clip.mov"), silent = dir.appendingPathComponent("silent.mov")
        try! await makeMovie(withAudio, audio: true)
        try! await makeMovie(silent, audio: false)
        func tracks(_ u: URL) async -> (video: Int, audio: Int, seconds: Double) {
            let a = AVURLAsset(url: u)
            let v = (try? await a.loadTracks(withMediaType: .video).count) ?? 0
            let s = (try? await a.loadTracks(withMediaType: .audio).count) ?? 0
            let d = (try? await a.load(.duration)).map(CMTimeGetSeconds) ?? 0
            return (v, s, d)
        }
        let src = await tracks(withAudio)
        precondition(src.video == 1 && src.audio == 1 && src.seconds > 0.5, "test movie \(src)")
        let mp4 = try! await convert(withAudio, to: .mp4, into: dir)
        let m = await tracks(mp4)
        precondition(mp4.pathExtension == "mp4" && m.video == 1 && m.audio == 1 && m.seconds > 0.5, "mp4 \(m)")
        let m4a = try! await convert(withAudio, to: .m4a, into: dir)
        let a = await tracks(m4a)
        precondition(m4a.pathExtension == "m4a" && a.video == 0 && a.audio == 1 && a.seconds > 0.5, "m4a \(a)")
        let silentMP4 = try! await convert(silent, to: .mp4, into: dir)
        let sm = await tracks(silentMP4)
        precondition(sm.video == 1 && sm.audio == 0, "silent mp4 \(sm)")
        // No audio track: M4A fails with a message and leaves no file.
        let before = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        let silentM4A = try? await convert(silent, to: .m4a, into: dir)
        precondition(silentM4A == nil, "m4a of a silent movie must fail")
        // Cancelled: the export stops and no output file is left.
        let task = Task { @MainActor in try await convert(withAudio, to: .mp4, into: dir) }
        task.cancel()
        let cancelled = try? await task.value
        precondition(cancelled == nil, "cancelled conversion must fail")
        // Cancel after AVFoundation has accepted the export, while the cancellation handler is active.
        let active = Task {
            try await media(withAudio, to: dir.appendingPathComponent("cancel.mp4"), format: .mp4) {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do { try await active.value; preconditionFailure("active export survived cancellation") }
        catch is CancellationError {}
        catch { preconditionFailure("unexpected export error: \(error)") }
        // Damaged file: fails with a message.
        let broken = dir.appendingPathComponent("broken.mov")
        try! Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: broken)
        let damaged = try? await convert(broken, to: .mp4, into: dir)
        precondition(damaged == nil, "damaged movie must fail")
        let after = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        precondition(after.subtracting(before) == ["broken.mov"], "failed conversions left files: \(after.subtracting(before))")
        print("converter video test: mp4 \(m), m4a \(a), silent mp4 \(sm); silent-to-m4a, cancelled before and during export, and damaged failed cleanly")
    }

    /// A 1 s, 64 x 64 H.264 movie, with a silent AAC track when `audio`.
    static func makeMovie(_ url: URL, audio: Bool) async throws {
        let w = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        w.add(video)
        var sound: AVAssetWriterInput?
        if audio {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
            w.add(i); sound = i
        }
        guard w.startWriting() else { throw w.error ?? Failure(message: "writer") }
        w.startSession(atSourceTime: .zero)
        for f in 0..<30 {
            while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            memset(CVPixelBufferGetBaseAddress(pb!), Int32(f * 8), CVPixelBufferGetDataSize(pb!))
            CVPixelBufferUnlockBaseAddress(pb!, [])
            adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 30))
        }
        video.markAsFinished()
        if let sound {
            var asbd = AudioStreamBasicDescription(mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM,
                                                   mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                                   mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
                                                   mBitsPerChannel: 16, mReserved: 0)
            var fmt: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
            let frames = 4410
            for chunk in 0..<10 {
                while !sound.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                var block: CMBlockBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: frames * 2, blockAllocator: nil,
                                                   customBlockSource: nil, offsetToData: 0, dataLength: frames * 2, flags: 0, blockBufferOut: &block)
                CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: frames * 2)
                var sample: CMSampleBuffer?
                CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!, sampleCount: frames,
                                                                     presentationTimeStamp: CMTime(value: CMTimeValue(chunk * frames), timescale: 44100),
                                                                     packetDescriptions: nil, sampleBufferOut: &sample)
                sound.append(sample!)
            }
            sound.markAsFinished()
        }
        await w.finishWriting()
        guard w.status == .completed else { throw w.error ?? Failure(message: "writer did not finish") }
    }

    /// textutil writes an ODT from text; its content.xml gets an image whose source is the local listener.
    static func makeLinkedODT(in dir: URL, port: Int) -> URL? {
        let work = dir.appendingPathComponent("odt", isDirectory: true)
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let txt = work.appendingPathComponent("plain.txt")
        try? "Hello ODT".write(to: txt, atomically: true, encoding: .utf8)
        func run(_ tool: String, _ args: [String], in cwd: URL) -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.currentDirectoryURL = cwd
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit(); return p.terminationStatus == 0
        }
        let odt = dir.appendingPathComponent("linked.odt")
        guard run("/usr/bin/textutil", ["-convert", "odt", "plain.txt", "-output", odt.path], in: work),
              run("/usr/bin/unzip", ["-q", "-o", odt.path, "content.xml", "-d", work.path], in: work) else { return nil }
        let content = work.appendingPathComponent("content.xml")
        guard var xml = try? String(contentsOf: content, encoding: .utf8), let end = xml.range(of: "</office:text>") else { return nil }
        let image = "<text:p><draw:frame draw:name=\"i\" svg:width=\"1in\" svg:height=\"1in\"><draw:image xlink:href=\"http://127.0.0.1:\(port)/odt.png\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\"/></draw:frame></text:p>"
        xml.insert(contentsOf: image, at: end.lowerBound)
        for ns in ["xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\"", "xmlns:xlink=\"http://www.w3.org/1999/xlink\"",
                   "xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\""] where !xml.contains(ns.components(separatedBy: "=")[0] + "=") {
            if let r = xml.range(of: "<office:document-content") { xml.insert(contentsOf: " " + ns, at: r.upperBound) }
        }
        guard (try? xml.write(to: content, atomically: true, encoding: .utf8)) != nil,
              run("/usr/bin/zip", ["-q", odt.path, "content.xml"], in: work) else { return nil }
        return odt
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
        // ODT made by textutil, with an external image link added to its content.xml.
        guard let odt = makeLinkedODT(in: dir, port: port) else { preconditionFailure("could not create linked ODT") }
        let plain = try! await convert(odt, to: .txt, into: dir)
        precondition(try! String(contentsOf: plain, encoding: .utf8).contains("Hello ODT"))
        let pdf = try! await convert(odt, to: .pdf, into: dir)
        precondition(try! Data(contentsOf: pdf).starts(with: Data("%PDF".utf8)))
        print("converter remote-content test: ODT with an external image link converted to TXT and PDF")
        // A .txt holding HTML stays plain text; HTML is not a convertible input.
        precondition(try! loadText(dir.appendingPathComponent("linked.txt")).string.hasPrefix("<html>"))
        precondition(targets(for: dir.appendingPathComponent("linked.html")).isEmpty && (try? loadText(dir.appendingPathComponent("linked.html"))) == nil)
        try? await Task.sleep(for: .seconds(1.5))
        let n = hits.lock.withLock { hits.n }
        print("converter remote-content test: \(n) requests to 127.0.0.1:\(port)")
        precondition(n == 0, "a document made Notchly contact a server")
    }
}
