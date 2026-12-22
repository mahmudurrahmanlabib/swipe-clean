import SwiftUI
import Quartz

let trashRed = Color(red: 0.90, green: 0.27, blue: 0.24), keepGreen = Color(red: 0.16, green: 0.65, blue: 0.40)
func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
func ago(_ d: Date) -> String { d.formatted(.relative(presentation: .named)) }

struct RootView: View {
    @ObservedObject var m: Model
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            if m.levels.isEmpty { HomeView(m: m) } else { DeckView(m: m) }
            if let u = m.preview {
                Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { m.preview = nil }
                VStack(spacing: 10) {
                    QuickLook(url: u).clipShape(RoundedRectangle(cornerRadius: 12))
                    Text("Space or Esc to close").font(.callout).foregroundStyle(.white.opacity(0.8))
                }.padding(28)
            }
            if let b = m.banner {
                Text(b).font(.callout.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule()).shadow(radius: 8, y: 2)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 58).padding(.horizontal, 30)
                    .transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
            }
        }
        .frame(minWidth: 720, minHeight: 640)
        .sheet(isPresented: $m.showLog) { LogView(m: m) }
    }
}

struct QuickLook: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!; v.previewItem = url as NSURL; return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

// MARK: Start screen

struct HomeView: View {
    @ObservedObject var m: Model
    private let places: [(String, String)] = [("Downloads", "arrow.down.circle"), ("Desktop", "menubar.dock.rectangle"),
        ("Documents", "doc.text"), ("Movies", "film"), ("Pictures", "photo"), ("Music", "music.note")]
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where do you want to clean up?").font(.system(size: 30, weight: .bold))
                Text("Swipe left to trash, right to keep. Anything you trash can be put back.").font(.title3).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                ForEach(places, id: \.0) { p in
                    tile(p.0, p.1) { m.open(Disk.home.appendingPathComponent(p.0)) }
                }
                tile("Home folder", "house") { m.open(Disk.home) }
                tile("Choose a folder…", "folder.badge.plus") {
                    let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false
                    if o.runModal() == .OK, let u = o.url { m.open(u) }
                }
                tile("Trashed files", "trash") { m.showLog = true }
            }
            if m.freed > 0 {
                Text("\(bytes(m.freed)) sent to the Trash with Swipe Clean. Empty the Trash in Finder to get the space back.")
                    .foregroundStyle(.secondary)
            }
        }.frame(maxWidth: 720).padding(40)
    }
    private func tile(_ name: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Color.accentColor).frame(height: 30)
                Text(name).font(.headline)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: Deck

struct DeckView: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { g in
                let size = CGSize(width: min(g.size.width - 60, 760), height: g.size.height - 34)
                ZStack {
                    if m.top == nil && m.leaving.isEmpty { done }
                    ForEach(shown) { item in
                        let depth = m.level?.items.prefix(3).firstIndex(of: item) ?? 0
                        CardHolder(m: m, drag: m.drag, item: item, isTop: item.id == m.top?.id, depth: depth, size: size)
                            .zIndex(m.leaving.contains(item) ? 10 : Double(5 - depth))
                    }
                }.frame(width: g.size.width, height: g.size.height)
            }
            controls
        }
    }
    private var shown: [Item] {
        let next = Array(m.level?.items.prefix(3) ?? [])
        return m.leaving.filter { l in !next.contains { $0.id == l.id } } + next
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button { m.home() } label: { Image(systemName: "house") }.help("Start screen")
            ForEach(Array(m.levels.enumerated()), id: \.offset) { n, l in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                Button(l.url.lastPathComponent) { m.jump(to: n) }.fontWeight(n == m.levels.count - 1 ? .semibold : .regular)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if m.measuring { ProgressView().controlSize(.small).help("Measuring folders") }
            if let l = m.level { Text("\(l.items.count) of \(l.total) left").foregroundStyle(.secondary).monospacedDigit().fixedSize() }
            Picker("", selection: $m.sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) } }.labelsHidden().fixedSize()
            Button { m.showLog = true } label: { Label(bytes(m.freed), systemImage: "trash").labelStyle(.titleAndIcon) }
                .help("See and put back trashed files").fixedSize()
        }.buttonStyle(.borderless).padding(.horizontal, 20).padding(.vertical, 12)
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 22) {
            round("xmark", "Trash", "←", trashRed, 64) { m.decide(.trash) }.disabled(m.top == nil)
            round("arrow.uturn.backward", "Undo", "Z", .secondary, 46) { m.undo() }.disabled(m.undos.isEmpty)
            if m.top?.isFolder == true { round("folder", "Look inside", "↑", .accentColor, 46) { m.lookInside() } }
            else { round("eye", "Preview", "Space", .accentColor, 46) { m.preview = m.top?.url }.disabled(m.top == nil) }
            round("arrow.up.backward", m.levels.count > 1 ? "Go back up" : "Start screen", "Esc", .secondary, 46) { m.up() }
            round("checkmark", "Keep", "→", keepGreen, 64) { m.decide(.keep) }.disabled(m.top == nil)
        }.padding(.top, 6).padding(.bottom, 20)
    }
    private func round(_ icon: String, _ label: String, _ key: String, _ c: Color, _ d: CGFloat, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: d * 0.36, weight: .bold)).foregroundStyle(c)
                    .frame(width: d, height: d).background(Color(nsColor: .controlBackgroundColor), in: Circle())
                    .overlay(Circle().strokeBorder(c.opacity(0.35), lineWidth: 1.5)).frame(height: 64)
                Text(label).font(.callout.weight(.medium))
                Text(key).font(.caption).foregroundStyle(.secondary)
            }.frame(width: 88).contentShape(Rectangle())
        }.buttonStyle(.plain).focusable(false)
    }

    private var done: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle").font(.system(size: 54)).foregroundStyle(keepGreen)
            Text("“\(m.level?.url.lastPathComponent ?? "")” is done").font(.title2.bold())
            Text("You have decided on everything in here.").foregroundStyle(.secondary)
            HStack {
                Button("Go through kept files again") { m.reviewAgain() }
                Button(m.levels.count > 1 ? "Go back up" : "Pick another folder") { m.up() }.buttonStyle(.borderedProminent)
            }
        }
    }
}

struct CardHolder: View {
    @ObservedObject var m: Model
    @ObservedObject var drag: Drag
    let item: Item; let isTop: Bool; let depth: Int; let size: CGSize
    var body: some View {
        let own = m.offsets[item.id] ?? 0
        let x = own + (isTop ? drag.offset.width : 0), y = isTop ? drag.offset.height * 0.4 : 0
        let front = isTop || own != 0
        CardView(item: item, info: m.info(item))
            .frame(width: max(size.width, 100), height: max(size.height, 100))
            .overlay(alignment: .topLeading) { stamp("KEEP", keepGreen, -12).opacity(min(1, max(0, x / 120))) }
            .overlay(alignment: .topTrailing) { stamp("TRASH", trashRed, 12).opacity(min(1, max(0, -x / 120))) }
            .scaleEffect(front ? 1 : 1 - CGFloat(depth) * 0.035)
            .offset(x: x, y: y + (front ? 0 : CGFloat(depth) * 13))
            .rotationEffect(.degrees(Double(max(-1400, min(1400, x))) / 45), anchor: .bottom)
            .animation(.easeOut(duration: 0.18), value: depth)
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { if isTop { drag.offset = $0.translation } }
                .onEnded { if isTop { letGo(m, $0.translation, $0.predictedEndTranslation.width) } })
            .onTapGesture(count: 2) { if isTop { m.lookInside() } }
            .allowsHitTesting(isTop)
    }
    private func stamp(_ s: String, _ c: Color, _ angle: Double) -> some View {
        Text(s).font(.system(size: 34, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6)
            .background(c, in: RoundedRectangle(cornerRadius: 10)).rotationEffect(.degrees(angle)).padding(28)
    }
}

/// Shared by mouse drags and two-finger trackpad swipes.
func letGo(_ m: Model, _ t: CGSize, _ predicted: CGFloat) {
    let far = abs(t.width) > 130 || (abs(t.width) > 40 && abs(predicted) > 380 && predicted * t.width > 0)
    if far && abs(t.width) > abs(t.height) { m.decide(t.width < 0 ? .trash : .keep) }
    else {
        withAnimation(.spring(duration: 0.3)) { m.drag.offset = .zero }
        if t.height < -130 && abs(t.height) > abs(t.width) * 1.5 { m.lookInside() }
    }
}

struct CardView: View {
    let item: Item
    @ObservedObject var info: CardInfo
    var body: some View {
        VStack(spacing: 0) {
            Group { if item.isFolder { folder } else { file } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.045)).clipped()
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name).font(.system(size: 21, weight: .bold)).lineLimit(2).truncationMode(.middle)
                Text(facts).foregroundStyle(.secondary).lineLimit(2)
                if let k = info.totals?.kinds, item.isFolder, !k.isEmpty {
                    Text("Mostly " + k.map { "\($0.1.formatted()) .\($0.0)" }.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                }
                if let g = info.git {
                    Label(g, systemImage: "arrow.triangle.branch").font(.callout.weight(.medium))
                        .foregroundStyle(g.hasSuffix("everything pushed") ? Color.secondary : .orange)
                }
                if !info.hidden.isEmpty && item.isFolder {
                    Label("Hidden: " + info.hidden.prefix(4).joined(separator: ", ") + (info.hidden.count > 4 ? " and \(info.hidden.count - 4) more" : ""), systemImage: "eye.slash")
                        .font(.callout.weight(.medium)).foregroundStyle(info.childCount == 0 ? .orange : .secondary).lineLimit(1)
                }
                if let n = info.totals?.repos, n > 0 {
                    Label("Has \(n) Git project\(n == 1 ? "" : "s") deeper inside", systemImage: "arrow.triangle.branch")
                        .font(.callout.weight(.medium)).foregroundStyle(.orange)
                }
                if item.inCloud { Label("Stored in iCloud, not on this Mac", systemImage: "icloud").foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 16)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary))
        .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
    }

    private var facts: String {
        if item.isFolder {
            guard let t = info.totals else { return "Folder · measuring…" }
            return "Folder · \(bytes(t.bytes)) · \(t.files.formatted()) files" + (t.files > 0 ? " · last changed \(ago(t.newest))" : "")
        }
        var s = "\(item.kind) · \(bytes(item.size)) · added \(ago(item.added))"
        if let d = info.lastOpened { s += " · last opened \(ago(d))" }
        return s
    }

    @ViewBuilder private var file: some View {
        if let t = info.text {
            Text(t).font(.system(size: 12, design: .monospaced)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(20).background(Color(nsColor: .textBackgroundColor))
        } else if let i = info.image {
            if info.isIcon { Image(nsImage: i).resizable().scaledToFit().frame(width: 150, height: 150) }
            else { Image(nsImage: i).resizable().scaledToFit().padding(14) }
        } else { ProgressView() }
    }

    private var folder: some View {
        VStack(spacing: 14) {
            if info.childCount == 0 { Image(systemName: "folder").font(.system(size: 70)).foregroundStyle(.tertiary); Text(info.hidden.isEmpty ? "Empty folder" : "Only hidden files in here").foregroundStyle(.secondary) }
            else {
                GeometryReader { g in
                    let w = (g.size.width - 42) / 4, h = (g.size.height - 14) / 2
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 14), count: 4), spacing: 14) {
                        ForEach(info.children) { c in
                            VStack(spacing: 6) {
                                Image(nsImage: c.image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                                Text(c.name).font(.caption).lineLimit(1).truncationMode(.middle)
                            }.frame(width: w, height: max(h, 40))
                        }
                    }
                }
                if let n = info.childCount, n > info.children.count {
                    Text("and \((n - info.children.count).formatted()) more inside").font(.callout).foregroundStyle(.secondary)
                }
            }
        }.padding(20)
    }
}

// MARK: Trashed files

struct LogView: View {
    @ObservedObject var m: Model
    var body: some View {
        let log = m.saved.log.filter { $0.trashed != nil }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Trashed files").font(.title2.bold()); Spacer()
                Button("Open Trash in Finder") { NSWorkspace.shared.open(Disk.home.appendingPathComponent(".Trash")) }
                Button("Done") { m.showLog = false }.keyboardShortcut(.defaultAction)
            }
            if log.isEmpty { Text("Nothing trashed yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                List(log) { r in
                    HStack(spacing: 12) {
                        Image(systemName: r.isFolder ? "folder" : "doc").foregroundStyle(.secondary).frame(width: 20)
                        VStack(alignment: .leading) {
                            Text(r.name).lineLimit(1).truncationMode(.middle)
                            Text((r.original as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(bytes(r.bytes)).foregroundStyle(.secondary).monospacedDigit()
                        Button("Put back") { m.putBack(r) }
                    }.padding(.vertical, 3)
                }
            }
            Text("Files stay in the Mac Trash until you empty it in Finder.").font(.callout).foregroundStyle(.secondary)
        }.padding(20).frame(width: 640, height: 480)
            .onAppear {   // files already gone from the Trash can no longer be put back
                m.saved.log.removeAll { r in r.trashed.map { !exists($0) } ?? false }
            }
    }
}
