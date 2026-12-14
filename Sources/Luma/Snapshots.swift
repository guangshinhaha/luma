#if DEBUG
import SwiftUI

@MainActor func snapshots(_ store: Store) {
    Task {
        try? await Task.sleep(for: .milliseconds(650))
        guard let window = NSApp.windows.first(where: { $0.contentView != nil && $0.frame.width >= 800 }) else { exit(2) }
        @MainActor func capture(_ key: String) async {
            try? await Task.sleep(for: .milliseconds(420))
            guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .nominalResolution]) else { exit(3) }
            try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/\(key).png"))
        }
        store.library.name = "Alex"
        window.setContentSize(NSSize(width: 1130, height: 766))
        await capture("home")
        window.setContentSize(NSSize(width: 860, height: 610))
        await capture("compact")
        store.sidebar = false
        await capture("collapsed")
        store.sidebar = true
        try? await Task.sleep(for: .milliseconds(300))
        window.makeKeyAndOrderFront(nil)
        store.draft = "First line"
        try? await Task.sleep(for: .milliseconds(200))
        let multiline = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        window.sendEvent(multiline)
        try? await Task.sleep(for: .milliseconds(200))
        print("Multiline input:", store.draft.debugDescription)
        guard store.draft.contains(where: { $0.isNewline }) else { exit(8) }
        store.draft = "/task Prepare the launch brief tomorrow"
        try? await Task.sleep(for: .milliseconds(200))
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        window.sendEvent(event)
        try? await Task.sleep(for: .milliseconds(250))
        print("Return submitted task:", store.library.tasks.count == 1)
        guard store.library.tasks.count == 1 else { exit(5) }
        store.send("/note Design critique\nReview the new icons with the team.")
        store.send("Plan my day")
        await capture("chat")
        store.navigate(.tasks)
        await capture("tasks")
        store.navigate(.notes)
        await capture("notes")
        store.navigate(.files)
        await capture("files")
        store.panel = .settings
        try? await Task.sleep(for: .milliseconds(500))
        if let sheet = window.attachedSheet,
           let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(sheet.windowNumber), [.boundsIgnoreFraming, .nominalResolution]) {
            try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/settings.png"))
        }
        store.panel = nil
        try? await Task.sleep(for: .milliseconds(400))
        store.newChat()
        let source = store.location.deletingLastPathComponent().appendingPathComponent("Roadmap.txt")
        try! "The project launch is on Friday. The team chose the name Cloud Nine.".write(to: source, atomically: true, encoding: .utf8)
        store.attach([source])
        for _ in 0..<50 {
            if !store.working { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard store.attachments.count == 1 else { exit(6) }
        await capture("attached")
        store.send("What day is the launch? Answer with only the day of the week.")
        await capture("thinking")
        for _ in 0..<240 {
            if store.generating == nil { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        let answer = store.chat?.messages.last?.text ?? ""
        print("Model response:", answer)
        await capture("answer")
        guard answer.lowercased().contains("friday") else { exit(4) }
        store.send("Write a very long fictional tale.")
        try? await Task.sleep(for: .milliseconds(260))
        store.stop()
        print("Cancellation:", store.generating == nil)
        guard store.chat?.messages.last?.text.contains("Stopped") == true else { exit(7) }
        let folder = store.location.deletingLastPathComponent()
        if UUID(uuidString: folder.lastPathComponent) != nil { try? FileManager.default.removeItem(at: folder) }
        exit(0)
    }
}
#endif
