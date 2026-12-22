import SwiftUI

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    return a.firstIndex(of: name).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
}
let stateDir = argument("--state").map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SwipeClean")
let model = Model(stateDir: stateDir)

@main struct SwipeCleanApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("Swipe Clean", id: "main") { RootView(m: model) }
            .defaultSize(width: 900, height: 820)
            .commands { CommandGroup(replacing: .undoRedo) { Button("Undo") { model.undo() }.keyboardShortcut("z") } }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    private var swipe = CGSize.zero, swiping = false

    func applicationDidFinishLaunching(_ n: Notification) {
        if let dir = argument("--selftest"), let out = argument("--out") { SelfTest.run(dir, out); return }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { self.key($0) ? nil : $0 }
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { self.scroll($0) ? nil : $0 }
        if let dir = argument("--tour"), let out = argument("--out") { DispatchQueue.main.async { Tour.run(dir, out) }; return }
        if let d = argument("--open") { model.open(URL(fileURLWithPath: d)) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        model.finish { a.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func key(_ e: NSEvent) -> Bool {
        guard !model.showLog, NSApp.modalWindow == nil, !model.levels.isEmpty,
              e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let code = e.keyCode
        if model.preview != nil && (code == 49 || code == 53) { if !e.isARepeat { model.preview = nil }; return true }
        guard [123, 124, 125, 126, 36, 49, 53, 6].contains(code) else { return false }
        if e.isARepeat { return true }   // holding a key down must never trash a run of files
        switch code {
        case 123: model.decide(.trash)
        case 124: model.decide(.keep)
        case 126, 36: model.lookInside()
        case 49: model.preview = model.top?.url
        case 53: model.up()
        case 6: model.undo()
        default: break
        }
        return true
    }

    /// Two-finger trackpad swipe moves the card like a finger would.
    private func scroll(_ e: NSEvent) -> Bool {
        guard !model.showLog, model.preview == nil, NSApp.modalWindow == nil, model.top != nil, e.hasPreciseScrollingDeltas else { return false }
        if !e.momentumPhase.isEmpty { return true }
        if e.phase.contains(.began) { swiping = true; swipe = .zero }
        guard swiping else { return false }
        let s: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1
        swipe.width += e.scrollingDeltaX * s; swipe.height += e.scrollingDeltaY * s
        if e.phase.contains(.ended) { swiping = false; letGo(model, swipe, swipe.width) }
        else if e.phase.contains(.cancelled) { swiping = false; withAnimation { model.drag.offset = .zero } }
        else { model.drag.offset = swipe }
        return true
    }
}
