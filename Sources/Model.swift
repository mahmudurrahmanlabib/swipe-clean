import SwiftUI
import QuickLookThumbnailing

enum Sort: String, CaseIterable { case biggest = "Biggest first", oldest = "Oldest first", newest = "Newest first", name = "Name" }

struct Level { let url: URL; var items: [Item]; var total: Int }   // items.first is the top card

struct Saved: Codable { var kept: Set<String> = []; var log: [TrashRecord] = [] }

// MARK: What one card shows, loaded ahead of time

final class CardInfo: ObservableObject {
    struct Child: Identifiable { let id: String; let name: String; var image: NSImage; let isFolder: Bool }
    @Published var image: NSImage?
    @Published var isIcon = false
    @Published var text: String?
    @Published var totals: Totals?
    @Published var children: [Child] = []
    @Published var childCount: Int?
    @Published var hidden: [String] = []
    @Published var git: String?
    @Published var lastOpened: Date?
    private static let work = DispatchQueue(label: "cards", qos: .userInitiated, attributes: .concurrent)

    init(_ item: Item) { item.isFolder ? loadFolder(item) : loadFile(item) }

    private func loadFile(_ item: Item) {
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        Self.work.async {
            let used = MDItemCreateWithURL(nil, item.url as CFURL).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            var text: String?
            if let t = item.type, t.conforms(to: .text), !t.conforms(to: .html), !t.conforms(to: .rtf), !item.inCloud, !item.isLink,
               let h = try? FileHandle(forReadingFrom: item.url) {
                text = (try? h.read(upToCount: 5000)).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) }
                try? h.close()
            }
            DispatchQueue.main.async {
                self.lastOpened = used
                if let text, !text.isEmpty { self.text = text }
            }
            if text?.isEmpty == false { return }
            guard !item.inCloud, !item.isLink else {
                DispatchQueue.main.async { self.image = icon; self.isIcon = true }; return
            }
            Self.thumb(item.url, 1000) { img in self.image = img ?? icon; self.isIcon = img == nil }
        }
    }

    private func loadFolder(_ item: Item) {
        TotalsStore.shared.get(item.url.path, card: true) { [weak self] in self?.totals = $0 }
        Self.work.async {
            let all = (try? Disk.list(item.url)) ?? []
            // Pictures and films say the most about a folder, so show those first.
            func rank(_ i: Item) -> Int {
                if let t = i.type, t.conforms(to: .image) || t.conforms(to: .movie) || t.conforms(to: .pdf) { return 0 }
                return i.isFolder ? 1 : 2
            }
            let hidden = (try? Disk.hiddenNames(item.url)) ?? []
            let pick = Array(all.sorted { (rank($0), $1.modified) < (rank($1), $0.modified) }.prefix(8))
            DispatchQueue.main.async {
                self.childCount = all.count; self.hidden = hidden
                self.children = pick.map { Child(id: $0.id, name: $0.name, image: NSWorkspace.shared.icon(forFile: $0.url.path), isFolder: $0.isFolder) }
                for c in pick where !c.isFolder && !c.inCloud && !c.isLink {
                    Self.thumb(c.url, 260) { img in
                        if let img, let n = self.children.firstIndex(where: { $0.id == c.id }) { self.children[n].image = img }
                    }
                }
            }
            let g = gitWarning(item.url)
            DispatchQueue.main.async { self.git = g }
        }
    }

    private static func thumb(_ url: URL, _ side: CGFloat, done: @escaping (NSImage?) -> Void) {
        let r = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side), scale: 1, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: r) { rep, _ in
            DispatchQueue.main.async { done(rep?.nsImage) }
        }
    }
}

final class Drag: ObservableObject { @Published var offset = CGSize.zero }

// MARK: App state

final class Model: ObservableObject {
    enum Choice { case trash, keep }
    struct Undo { let recordID: UUID?; let levels: [Level]; let kept: Set<String>; let itemID: String; let side: CGFloat }

    @Published var levels: [Level] = []
    @Published var offsets: [String: CGFloat] = [:]   // cards flying out or back in
    @Published var leaving: [Item] = []
    @Published var saved = Saved()
    @Published var undos: [Undo] = []
    @Published var banner: String?
    @Published var preview: URL?
    @Published var showLog = false
    @Published var measuring = false
    @Published var sort: Sort = Sort(rawValue: UserDefaults.standard.string(forKey: "sort") ?? "") ?? .biggest {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "sort"); resort() }
    }
    let drag = Drag()
    private var infos: [String: CardInfo] = [:]
    private var infoOrder: [String] = []
    private var bannerID = 0
    private let stateFile: URL
    private let saveQueue = DispatchQueue(label: "save")

    init(stateDir: URL) {
        try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        stateFile = stateDir.appendingPathComponent("state.json")
        if let d = try? Data(contentsOf: stateFile) {
            if let s = try? JSONDecoder().decode(Saved.self, from: d) { saved = s }
            else { try? FileManager.default.moveItem(at: stateFile, to: stateDir.appendingPathComponent("state-unreadable-\(Int(Date().timeIntervalSince1970)).json")) }
        }
    }

    var level: Level? { levels.last }
    var top: Item? { levels.last?.items.first }
    var freed: Int64 { saved.log.filter { $0.trashed != nil }.reduce(0) { $0 + $1.bytes } }

    private func save() {
        let s = saved, f = stateFile
        saveQueue.async { if let d = try? JSONEncoder().encode(s) { try? d.write(to: f, options: .atomic) } }
    }
    /// Lets pending moves finish and be written down before the app quits.
    func finish(_ done: @escaping () -> Void) {
        Trash.queue.async { DispatchQueue.main.async { self.saveQueue.async { DispatchQueue.main.async(execute: done) } } }
    }

    func say(_ s: String) {
        bannerID += 1; let n = bannerID
        withAnimation { banner = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if n == self.bannerID { withAnimation { self.banner = nil } } }
    }

    func info(_ i: Item) -> CardInfo {
        if let c = infos[i.id] { return c }
        let c = CardInfo(i); infos[i.id] = c; infoOrder.append(i.id)
        if infoOrder.count > 80 { infos[infoOrder.removeFirst()] = nil }
        return c
    }
    private func forget(_ path: String) { infos[path] = nil; infoOrder.removeAll { $0 == path }; TotalsStore.shared.forget(path) }
    private func preload() { level?.items.prefix(6).forEach { _ = info($0) } }

    // MARK: Moving around

    @discardableResult func open(_ url: URL) -> Bool {
        do {
            let all = try Disk.list(url)
            if all.isEmpty {
                let h = try Disk.hiddenNames(url)
                say(h.isEmpty ? "“\(url.lastPathComponent)” is empty." : "“\(url.lastPathComponent)” has only hidden files: \(h.prefix(4).joined(separator: ", "))")
                return false
            }
            let left = all.filter { !saved.kept.contains($0.id) }
            leaving = []; offsets = [:]
            levels.append(Level(url: url, items: sorted(left), total: left.count))
            preload(); measure(fresh: true)
            return true
        } catch {
            say("macOS did not allow opening “\(url.lastPathComponent)”. Allow it in System Settings › Privacy & Security › Files & Folders.")
            return false
        }
    }

    func lookInside() {
        guard let t = top else { return }
        if t.isFolder { open(t.url) } else { preview = t.url }
    }

    func up() {
        guard let l = levels.popLast() else { return }
        leaving = []; offsets = [:]
        forget(l.url.path); preload()
    }

    func home() { levels = []; leaving = []; offsets = [:]; infos = [:]; infoOrder = [] }
    func jump(to n: Int) { while levels.count > n + 1 { up() } }

    func reviewAgain() {
        guard let u = level?.url else { return }
        saved.kept = saved.kept.filter { !$0.hasPrefix(u.path + "/") }; save()
        levels.removeLast(); undos = []; open(u)
    }

    // MARK: Order

    private func size(_ i: Item) -> Int64 { i.isFolder ? TotalsStore.shared.cached(i.id)?.bytes ?? -1 : i.size }
    private func sorted(_ a: [Item]) -> [Item] {
        switch sort {
        case .biggest: return a.sorted { size($0) > size($1) }
        case .oldest: return a.sorted { $0.added < $1.added }
        case .newest: return a.sorted { $0.added > $1.added }
        case .name: return a.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
    private func resort() {
        guard let l = level else { return }
        levels[levels.count - 1].items = sorted(l.items); preload(); measure(fresh: true)
    }

    /// Folder sizes arrive late. If they arrive at once, sort everything;
    /// later, only the cards behind the current one, so it never changes under your hand.
    private func measure(fresh start: Bool = false) {
        measuring = false
        guard sort == .biggest, let l = level else { return }
        let began = Date()
        let folders = l.items.filter { $0.isFolder && TotalsStore.shared.cached($0.id) == nil }
        if folders.isEmpty { return }
        measuring = true
        var left = folders.count
        for f in folders {
            TotalsStore.shared.get(f.id, card: false) { [weak self] _ in
                left -= 1
                guard left == 0, let self else { return }
                guard self.level?.url == l.url, self.sort == .biggest, let now = self.level?.items, let first = now.first else { return }
                self.measuring = false
                let fresh = start && now.count == l.items.count && self.drag.offset == .zero && Date().timeIntervalSince(began) < 0.7
                self.levels[self.levels.count - 1].items = fresh ? self.sorted(now) : [first] + self.sorted(Array(now.dropFirst()))
                self.preload()
            }
        }
    }

    // MARK: Deciding

    func decide(_ c: Choice) {
        guard let t = top else { return }
        if c == .trash && Disk.protected.contains(t.id) {
            withAnimation(.spring(duration: 0.3)) { drag.offset = .zero }
            say("“\(t.name)” is a standard Mac folder, so it stays. Press ↑ to look inside."); return
        }
        preview = nil
        let side: CGFloat = c == .trash ? -1400 : 1400
        var rec: TrashRecord?
        if c == .trash {
            rec = TrashRecord(original: t.id, bytes: t.isFolder ? TotalsStore.shared.cached(t.id)?.bytes ?? 0 : t.size, isFolder: t.isFolder)
        }
        undos.append(Undo(recordID: rec?.id, levels: levels, kept: saved.kept, itemID: t.id, side: side))
        if undos.count > 300 { undos.removeFirst() }

        offsets[t.id] = drag.offset.width; leaving.append(t); drag.offset = .zero
        levels[levels.count - 1].items.removeFirst()
        withAnimation(.easeOut(duration: 0.28)) { offsets[t.id] = side }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard self.leaving.contains(where: { $0.id == t.id }) else { return }
            self.leaving.removeAll { $0.id == t.id }; self.offsets[t.id] = nil
        }

        if let rec {
            saved.log.insert(rec, at: 0)
            if saved.log.count > 2000 { saved.log.removeLast() }
            Trash.put(t.url, id: rec.id) { r in
                switch r {
                case .success(let p):
                    if let n = self.saved.log.firstIndex(where: { $0.id == rec.id }) { self.saved.log[n].trashed = p }
                case .failure(let e):
                    self.saved.log.removeAll { $0.id == rec.id }
                    self.undos.removeAll { $0.recordID == rec.id }
                    if exists(t.id), let n = self.levels.lastIndex(where: { $0.url == t.url.deletingLastPathComponent() }),
                       !self.levels[n].items.contains(t) { self.levels[n].items.append(t) }
                    self.say("Could not trash “\(t.name)”: \(e.localizedDescription)")
                }
                self.save()
            }
        } else { saved.kept.insert(t.id); save() }

        while let n = top, !exists(n.id) { levels[levels.count - 1].items.removeFirst() }
        preload(); finishFolder()
    }

    /// After the last card in a subfolder, step back out. If nothing is left in it, offer the empty folder itself.
    private func finishFolder() {
        guard levels.count > 1, let l = level, l.items.isEmpty else { return }
        Trash.queue.async {
            let full = ((try? Disk.list(l.url)) ?? []).isEmpty == false
            let hidden = (try? Disk.hiddenNames(l.url)) ?? []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard self.levels.count > 1, self.level?.url == l.url, self.level?.items.isEmpty == true else { return }
                self.up()
                guard self.top?.url == l.url else { return }
                if full {
                    self.saved.kept.insert(l.url.path); self.save()
                    self.levels[self.levels.count - 1].items.removeFirst()
                    self.say("Finished “\(l.url.lastPathComponent)”.")
                    self.preload(); self.finishFolder()
                } else if hidden.isEmpty { self.say("“\(l.url.lastPathComponent)” has nothing left in it. Trash the folder too?") }
                else { self.say("“\(l.url.lastPathComponent)” still has hidden files: \(hidden.prefix(4).joined(separator: ", ")). Trash the folder too?") }
            }
        }
    }

    func undo() {
        guard let u = undos.popLast() else { say("Nothing to undo."); return }
        preview = nil; drag.offset = .zero
        leaving = []; offsets = [u.itemID: u.side]
        saved.kept = u.kept; levels = u.levels
        withAnimation(.spring(duration: 0.32, bounce: 0.2)) { offsets[u.itemID] = 0 }
        for l in u.levels.dropFirst() { forget(l.url.path) }
        preload(); save(); measure()
        guard let id = u.recordID, saved.log.contains(where: { $0.id == id }) else { return }
        restore(id) { ok in
            if !ok, !exists(u.itemID), self.top?.id == u.itemID { self.levels[self.levels.count - 1].items.removeFirst(); self.preload() }
        }
    }

    func restore(_ id: UUID, done: @escaping (Bool) -> Void = { _ in }) {
        guard let rec = saved.log.first(where: { $0.id == id }) else { return done(false) }
        Trash.restore(rec) { e in
            if let e { self.say("Could not put back “\(rec.name)”: \(e.localizedDescription)"); return done(false) }
            self.saved.log.removeAll { $0.id == id }; self.save()
            TotalsStore.shared.forget(rec.original)
            done(true)
        }
    }

    /// Restore from the list: the file also returns to the deck if its folder is open.
    func putBack(_ rec: TrashRecord) {
        restore(rec.id) { ok in
            guard ok else { return }
            self.undos.removeAll { $0.recordID == rec.id }
            let u = URL(fileURLWithPath: rec.original), dir = u.deletingLastPathComponent()
            if let n = self.levels.lastIndex(where: { $0.url.path == dir.path }),
               let i = (try? Disk.list(dir))?.first(where: { $0.name == u.lastPathComponent }),
               !self.levels[n].items.contains(where: { $0.id == i.id }) { self.levels[n].items.append(i) }
            self.say("Put back “\(rec.name)”.")
        }
    }
}
