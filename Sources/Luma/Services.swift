import AppKit
import PDFKit
import Vision
import EventKit
import UniformTypeIdentifiers

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Documents {
    static func extract(_ url: URL) throws -> Attachment {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentTypeKey])
        guard info.isRegularFile == true, (info.fileSize ?? 0) < 40_000_000 else {
            throw Problem("Select a document under 40 MB.")
        }
        let type = info.contentType ?? .data
        var text = ""
        if type.conforms(to: .pdf) {
            guard let pdf = PDFDocument(url: url), !pdf.isLocked else { throw Problem("This PDF is locked or unreadable.") }
            for index in 0..<min(pdf.pageCount, 100) {
                text += (pdf.page(at: index)?.string ?? "") + "\n"
                if text.count > 12000 { break }
            }
        } else if type.conforms(to: .image) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            try VNImageRequestHandler(url: url).perform([request])
            text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        } else if type.conforms(to: .rtf) {
            text = try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        } else if let string = try? String(contentsOf: url, encoding: .utf8), !string.contains("\0") {
            text = string
        }
        guard !text.clean.isEmpty else { throw Problem("No readable text in \(url.lastPathComponent). Try a text PDF, UTF-8 file, RTF or image with text.") }
        return Attachment(title: url.lastPathComponent, content: String(text.clean.prefix(12001)))
    }

    static func category(_ url: URL) -> String {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        for (kind, title) in [(UTType.image,"Images"), (.audio,"Audio"), (.movie,"Videos"), (.archive,"Archives"), (.sourceCode,"Code"), (.text,"Documents"), (.pdf,"Documents"), (.presentation,"Presentations"), (.spreadsheet,"Spreadsheets")] {
            if type.conforms(to: kind) { return title }
        }
        return "Other"
    }

    static func organize(_ urls: [URL], into directory: URL) throws -> URL {
        let fm = FileManager.default
        let destination = directory.appendingPathComponent("Luma Files")
        try fm.createDirectory(at: destination, withIntermediateDirectories: false)
        do {
            for url in urls {
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Problem("Choose regular files only.") }
                let folder = destination.appendingPathComponent(category(url))
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                var target = folder.appendingPathComponent(url.lastPathComponent)
                var number = 1
                while fm.fileExists(atPath: target.path) {
                    number += 1
                    target = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + " \(number)")
                    if !url.pathExtension.isEmpty { target.appendPathExtension(url.pathExtension) }
                }
                try fm.copyItem(at: url, to: target)
            }
            return destination
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }
}

@MainActor final class Agenda {
    private let store = EKEventStore()
    var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func connect() async throws -> Bool { try await store.requestFullAccessToEvents() }
    func today() -> [Meeting] {
        guard authorized else { return [] }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let query = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: query).sorted { $0.startDate < $1.startDate }.map {
            Meeting(title: $0.title ?? "Untitled event", start: $0.startDate, end: $0.endDate,
                    allDay: $0.isAllDay, busy: $0.availability != .free && $0.status != .canceled)
        }
    }
}

enum Engine {
    static var helper: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/infer")
    }
    static var model: URL { Bundle.main.resourceURL!.appendingPathComponent("Luma.gguf") }
    static var available: Bool {
        FileManager.default.isExecutableFile(atPath: helper.path) && FileManager.default.fileExists(atPath: model.path)
    }

    @MainActor static func start(prompt: String, update: @escaping @MainActor (String, Int32?) -> Void) throws -> Process {
        guard available else { throw Problem("Open the full Luma.app bundle to use the on-device model.") }
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = helper
        process.arguments = [model.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global(qos: .userInitiated).async {
            try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try? input.fileHandleForWriting.close()
            var data = Data()
            var last = Date.distantPast
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                data.append(chunk)
                if Date().timeIntervalSince(last) > 0.06, let text = String(data: data, encoding: .utf8) {
                    last = Date()
                    DispatchQueue.main.async { update(text.clean, nil) }
                }
            }
            process.waitUntilExit()
            let final = String(decoding: data, as: UTF8.self).clean
            DispatchQueue.main.async { update(final, process.terminationStatus) }
        }
        return process
    }
}
