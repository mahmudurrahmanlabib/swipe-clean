import AppKit

/// Sends real key, mouse and trackpad events to the window on a throwaway folder, and saves pictures of each step.
enum Tour {
    @MainActor static func run(_ dir: String, _ out: String) {
        precondition(exists(dir + "/.swipe-clean-fixture"), "not a fixture")
        Task { @MainActor in
            let m = model, win = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }!
            var log: [String] = []
            @MainActor func check(_ s: String, _ ok: Bool) { log.append((ok ? "PASS " : "FAIL ") + s) }
            @MainActor func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            @MainActor func shot(_ n: String) {
                let v = win.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
                v.cacheDisplay(in: v.bounds, to: r)
                try? r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/\(n).png"))
            }
            @MainActor func key(_ c: UInt16, rep: Bool = false) {
                NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: rep, keyCode: c)!)
            }
            @MainActor func mouse(_ t: NSEvent.EventType, _ p: CGPoint) {
                NSApp.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            @MainActor func drag(_ dx: CGFloat, release: Bool = true) async {
                let c = CGPoint(x: win.frame.width / 2, y: win.frame.height / 2)
                mouse(.leftMouseDown, c)
                for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: c.x + dx * CGFloat(i) / 10, y: c.y)); await wait(0.02) }
                if release { mouse(.leftMouseUp, CGPoint(x: c.x + dx, y: c.y)) }
            }
            @MainActor func bring(_ name: String) {
                let i = m.levels[0].items.firstIndex { $0.name == name }!
                m.levels[0].items.insert(m.levels[0].items.remove(at: i), at: 0)
            }
            await wait(0.5); shot("0-home")
            m.open(URL(fileURLWithPath: dir)); m.sort = .biggest; await wait(2.5); shot("1-first")
            check("biggest first puts the big folder on top", m.top!.name == "Trip photos"); let first = m.top!, n = m.level!.items.count
            key(126); await wait(1.5); shot("2-inside"); check("up arrow looks inside", m.levels.count == 2)
            key(49); await wait(1.5); check("space previews", m.preview != nil); shot("3-preview")
            key(53); check("esc closes preview", m.preview == nil && m.levels.count == 2)
            key(53); check("esc goes back up", m.levels.count == 1 && m.top == first); await wait(0.5)
            for x in ["notes.txt", "old-project", "invoice.pdf", "blob.bin", "Empty one"] { bring(x); _ = m.info(m.top!); await wait(1.2); shot("4-\(x)") }
            let a = m.top!
            log.append("INFO active before drag: \(NSApp.isActive), key window: \(win.isKeyWindow)")
            NSApp.activate(ignoringOtherApps: true); win.makeKeyAndOrderFront(nil); await wait(0.5)
            log.append("INFO active now: \(NSApp.isActive), key window: \(win.isKeyWindow)")
            if !win.isKeyWindow { await drag(5); await wait(0.3) }   // macOS spends the first click on activating a window
            await drag(-300, release: false); await wait(0.1); shot("5-dragging")
            mouse(.leftMouseUp, CGPoint(x: win.frame.width / 2 - 300, y: win.frame.height / 2)); await wait(0.7)
            check("mouse drag left trashes", !exists(a.id) && m.top != a); key(6); await wait(0.7)
            check("Z puts it back", exists(a.id) && m.top?.id == a.id)
            await drag(60); await wait(0.5); check("short drag does nothing", m.top?.id == a.id && m.drag.offset == .zero)
            key(123, rep: true); await wait(0.3); check("held key does nothing", m.top?.id == a.id)
            await drag(300); await wait(0.5); check("mouse drag right keeps", exists(a.id) && m.saved.kept.contains(a.id)); key(6); await wait(0.4)
            for (dx, what) in [(-300, "trackpad swipe left trashes"), (300, "trackpad swipe right keeps")] {
                @MainActor func scroll(_ phase: Int64, _ x: Int) {
                    let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(x), wheel3: 0)!
                    e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                    let n = NSEvent(cgEvent: e)!; NSApp.sendEvent(n)
                }
                let inverted = NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!)!.isDirectionInvertedFromDevice
                let d = (inverted ? dx : -dx) / 10
                scroll(1, 0); for _ in 0..<10 { scroll(2, d); await wait(0.02) }; scroll(4, 0); await wait(0.6)
                check(what, dx < 0 ? !exists(a.id) : exists(a.id) && m.saved.kept.contains(a.id)); key(6); await wait(0.6)
                check("  and undo", exists(a.id) && m.top?.id == a.id)
            }
            let t0 = ProcessInfo.processInfo.systemUptime
            while m.top != nil { key(124) }
            log.append(String(format: "INFO %d keeps in %.1f ms", n, (ProcessInfo.processInfo.systemUptime - t0) * 1000))
            await wait(0.6); shot("6-done")
            for _ in 0..<n { key(6) }; await wait(0.6); check("undo all", m.level!.items.count == n && m.saved.kept.isEmpty); shot("7-undone")
            m.showLog = true; await wait(0.6)
            try? log.joined(separator: "\n").write(toFile: out + "/tour.txt", atomically: true, encoding: .utf8); exit(0)
        }
    }
}
