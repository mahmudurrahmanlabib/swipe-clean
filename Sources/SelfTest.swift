import Foundation

/// Drives the real model on a throwaway folder made by test.sh. Never point it at real files.
enum SelfTest {
    static var lines: [String] = []
    static func check(_ what: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + what) }
    static func settle(_ s: Double = 0.9) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func run(_ dir: String, _ out: String) {
        precondition(exists(dir + "/.swipe-clean-fixture"), "not a fixture")
        Task { @MainActor in
            let m = model, root = URL(fileURLWithPath: dir)
            func bring(_ name: String) { // put a named card on top
                let n = m.levels.count - 1, i = m.levels[n].items.firstIndex { $0.name == name }!
                m.levels[n].items.insert(m.levels[n].items.remove(at: i), at: 0)
            }
            func p(_ s: String) -> String { root.appendingPathComponent(s).path }
            m.sort = .name
            check("opens folder", m.open(root)); let start = m.levels[0].items.count
            check("hidden files left out", !m.levels[0].items.contains { $0.name.hasPrefix(".") })

            for name in ["plain.txt", "it's \"odd\" ünï 日本.txt", "folder", "link-to-outside"] {
                bring(name); m.decide(.trash); await settle()
                check("trash \(name)", !exists(p(name)) && exists(m.saved.log.first?.trashed ?? "/none"))
            }
            check("link target untouched", exists(root.deletingLastPathComponent().path + "/outside/precious.txt"))
            for _ in 0..<4 { m.undo() }
            await settle()
            check("undo x4 restores all", ["plain.txt", "it's \"odd\" ünï 日本.txt", "folder/a.txt", "link-to-outside"].allSatisfy { exists(p($0)) })
            check("deck back to full, log empty", m.levels[0].items.count == start && m.saved.log.isEmpty)

            bring("plain.txt"); m.decide(.trash); m.undo(); m.decide(.trash); m.undo(); await settle()
            check("instant trash/undo/trash/undo", exists(p("plain.txt")) && m.saved.log.isEmpty)

            bring("folder"); m.lookInside(); check("goes inside", m.levels.count == 2 && m.level!.items.count == 2)
            m.decide(.keep); m.decide(.trash); await settle(1.5)
            check("finished folder counts as kept, back up", m.levels.count == 1 && exists(p("folder")) && !m.levels[0].items.contains { $0.name == "folder" })
            m.undo(); check("undo returns inside the folder", m.levels.count == 2 && m.level!.items.count == 1); await settle()
            m.undo(); check("undo keep", m.level!.items.count == 2); m.up()

            bring("folder"); m.lookInside(); m.decide(.trash); m.decide(.trash); await settle(1.5)
            check("emptied folder is offered itself", m.levels.count == 1 && m.top?.name == "folder")
            m.decide(.trash); await settle(); check("empty folder trashed", !exists(p("folder")))
            m.undo(); m.undo(); m.undo(); await settle(1.5)
            check("undo rebuilds folder and files", exists(p("folder/a.txt")) && exists(p("folder/b.txt")))
            m.jump(to: 0)

            bring("plain.txt"); m.decide(.trash); await settle()
            try? "new".write(toFile: p("plain.txt"), atomically: true, encoding: .utf8)
            m.putBack(m.saved.log[0]); await settle()
            check("put back never overwrites a newer file", (try? String(contentsOfFile: p("plain.txt"), encoding: .utf8)) == "new" && m.saved.log.count == 1)
            try? FileManager.default.removeItem(atPath: p("plain.txt")); m.putBack(m.saved.log[0]); await settle()
            check("put back from list", exists(p("plain.txt")) && m.saved.log.isEmpty)

            m.home(); m.open(root); bring("secrets"); let c = m.info(m.top!); await settle()
            check("hidden-only folder is not called empty", c.childCount == 0 && c.hidden == [".env"])
            m.lookInside(); check("says which hidden files", m.levels.count == 1 && m.banner?.contains(".env") == true)
            bring("folder"); let g = m.info(m.top!); await settle(); check("finds Git projects deeper inside", g.totals?.repos == 1)
            check("standard folders are protected", ["Desktop", "Documents", "Downloads", "Pictures"].allSatisfy { Disk.protected.contains(NSHomeDirectory() + "/" + $0) })
            Disk.protected.insert(p("folder"))   // stand-in, so the refusal is never tried on a real folder
            m.home(); m.open(root); bring("folder"); m.decide(.trash); await settle()
            check("refuses to trash a protected folder", exists(p("folder/a.txt")) && m.top?.name == "folder" && m.saved.log.isEmpty)
            m.finish { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8); exit(0) }
        }
    }
}
