import SwiftUI
import ServiceManagement

enum SortMode: String, CaseIterable {
    case custom, name, added, lastOpened, frequency
    var title: String {
        switch self {
        case .custom: return "Personalizada"
        case .name: return "Nome"
        case .added: return "Data de Adição"
        case .lastOpened: return "Data da Última Abertura"
        case .frequency: return "Frequência de Uso"
        }
    }
}
enum Sensitivity: String, CaseIterable {
    case gentle, normal, fast
    var title: String { self == .gentle ? "Suave" : self == .normal ? "Normal" : "Rápida" }
    var threshold: CGFloat { self == .gentle ? 160 : self == .normal ? 110 : 60 }
}

final class LauncherModel: ObservableObject {
    private let ud = UserDefaults.standard
    @Published var query = ""
    @Published var page = 0
    @Published var dragOffset: CGFloat = 0
    var stride: CGFloat = 1400
    @Published private(set) var ordered: [AppItem] = []      // nível superior: apps fora de pasta + pastas
    private var flat: [AppItem] = []                           // todos os apps (busca)
    @Published var openFolder: String?
    @Published var editing = false                    // clique longo: ícones tremem e mostram o ×
    @Published var dragging: String?
    @Published var dropTarget: String?
    @Published var selection = Set<String>()        // bundle ids (⌘-clique)
    var apps: [AppItem] = [] { didSet { reorder() } }
    @Published var sort: SortMode { didSet { ud.set(sort.rawValue, forKey: "sort"); reorder() } }
    @Published var sensitivity: Sensitivity { didSet { ud.set(sensitivity.rawValue, forKey: "sensitivity") } }
    var onLaunch: (AppItem) -> Void = { _ in }
    var onClose: () -> Void = {}
    var onQuit: () -> Void = {}
    var onRestart: () -> Void = {}
    var onSettings: () -> Void = {}
    var cols: Int { Settings.shared.cols }
    var rows: Int { Settings.shared.rows }

    init() {
        sort = SortMode(rawValue: ud.string(forKey: "sort") ?? "") ?? .name   // .custom é válido
        sensitivity = Sensitivity(rawValue: ud.string(forKey: "sensitivity") ?? "") ?? .gentle
    }

    func reorder() {
        let byName: (AppItem, AppItem) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let pos = Dictionary(LayoutStore.shared.customOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let byCustom: (AppItem, AppItem) -> Bool = {
            switch (pos[$0.bundleId], pos[$1.bundleId]) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return byName($0, $1)
            }
        }
        let cmp: (AppItem, AppItem) -> Bool
        switch sort {
        case .custom: cmp = byCustom
        case .name: cmp = byName
        case .added: cmp = { $0.added != $1.added ? $0.added > $1.added : byName($0, $1) }
        case .lastOpened: cmp = { $0.lastOpened != $1.lastOpened ? $0.lastOpened > $1.lastOpened : byName($0, $1) }
        case .frequency: cmp = { $0.uses != $1.uses ? $0.uses > $1.uses : byName($0, $1) }
        }
        flat = apps.sorted(by: cmp)
        let byId = Dictionary(apps.map { ($0.bundleId, $0) }, uniquingKeysWith: { a, _ in a })
        let folders = LayoutStore.shared.folders
        let inFolder = Set(folders.flatMap(\.apps))
        let folderItems: [AppItem] = folders.compactMap { f in
            let kids = f.apps.compactMap { byId[$0] }
            guard !kids.isEmpty else { return nil }
            var it = AppItem(id: "folder:" + f.id, bundleId: "folder:" + f.id, name: f.name, url: URL(fileURLWithPath: "/"), icon: FolderIcon.make(kids.map(\.icon)))
            it.isFolder = true; it.children = kids
            return it
        }
        let top = apps.filter { !inFolder.contains($0.bundleId) } + folderItems
        ordered = top.sorted(by: sort == .custom ? byCustom : { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }      // fora do modo Personalizada, pastas vêm primeiro
            return cmp(a, b)
        })
    }

    var selectedApps: [AppItem] { flat.filter { selection.contains($0.bundleId) } }
    func toggleSelect(_ item: AppItem) {
        guard !item.isFolder else { return }
        if selection.contains(item.bundleId) { selection.remove(item.bundleId) } else { selection.insert(item.bundleId) }
    }
    func hideSelection() { selectedApps.forEach { Settings.shared.hide($0.id) }; selection = [] }
    func folderFromSelection() {
        let apps = selectedApps; guard let first = apps.first else { return }
        let id = LayoutStore.shared.createFolder(with: first.bundleId)
        apps.dropFirst().forEach { LayoutStore.shared.add($0.bundleId, toFolder: id) }
        selection = []; reorder()
    }
    func moveSelection(toFolder id: String) {
        let raw = id.replacingOccurrences(of: "folder:", with: "")
        selectedApps.forEach { LayoutStore.shared.add($0.bundleId, toFolder: raw) }
        selection = []; reorder()
    }
    /// Arrastar sobre uma pasta coloca o app dentro; sobre qualquer outro item, reordena.
    func drop(_ dragged: String, on target: String) {
        guard query.isEmpty, openFolder == nil else { return }
        if target.hasPrefix("folder:"), !dragged.hasPrefix("folder:"), let item = flat.first(where: { $0.bundleId == dragged }) {
            move(item, toFolder: target)
        } else { move(dragged, to: target) }
    }

    /// Agrupa os apps em pastas pela categoria declarada no Info.plist (categorias com 2+ apps).
    func organizeByCategory() {
        let names: [String: String] = ["productivity": "Produtividade", "developer-tools": "Desenvolvimento", "utilities": "Utilitários",
            "graphics-design": "Design", "photography": "Fotos", "social-networking": "Social", "entertainment": "Entretenimento",
            "music": "Música", "video": "Vídeo", "games": "Jogos", "business": "Negócios", "finance": "Finanças", "education": "Educação",
            "news": "Notícias", "reference": "Referência", "lifestyle": "Estilo de Vida", "healthcare-fitness": "Saúde", "medical": "Saúde",
            "travel": "Viagens", "sports": "Esportes", "weather": "Clima", "books": "Livros"]
        let groups = Dictionary(grouping: apps.filter { !$0.category.isEmpty }) { $0.category.replacingOccurrences(of: "public.app-category.", with: "") }
        var folders: [LayoutStore.Folder] = [], grouped = Set<String>()
        for key in groups.keys.sorted() {
            let members = groups[key]!.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            guard members.count >= 2 else { continue }
            let f = LayoutStore.Folder(id: UUID().uuidString, name: names[key] ?? key.capitalized, apps: members.map(\.bundleId))
            folders.append(f); members.forEach { grouped.insert($0.bundleId) }
        }
        let loose = apps.filter { !grouped.contains($0.bundleId) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.map(\.bundleId)
        LayoutStore.shared.replace(order: loose + folders.map { "folder:" + $0.id }, folders: folders)
        sort = .custom; reorder()
    }

    /// Abre a pasta ou lança o app.
    func activate(_ item: AppItem) {
        if item.isFolder { withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { openFolder = item.id } } else { onLaunch(item) }
    }
    func newFolder(with item: AppItem) { LayoutStore.shared.createFolder(with: item.bundleId); reorder() }
    func move(_ item: AppItem, toFolder id: String) { LayoutStore.shared.add(item.bundleId, toFolder: id.replacingOccurrences(of: "folder:", with: "")); reorder() }
    func takeOut(_ item: AppItem) { LayoutStore.shared.removeFromFolder(item.bundleId); reorder() }
    func ungroup(_ folder: AppItem) { openFolder = nil; LayoutStore.shared.ungroup(folder.id.replacingOccurrences(of: "folder:", with: "")); reorder() }
    func rename(_ folder: AppItem, to name: String) { LayoutStore.shared.renameFolder(folder.id.replacingOccurrences(of: "folder:", with: ""), to: name); reorder() }
    var folderItems: [AppItem] { ordered.filter(\.isFolder) }

    /// Reordenação por arraste: a ordem visível vira a ordem Personalizada.
    func move(_ dragged: String, to target: String) {
        guard query.isEmpty, dragged != target else { return }
        var ids = ordered.map(\.bundleId)
        guard let from = ids.firstIndex(of: dragged), let to = ids.firstIndex(of: target) else { return }
        ids.insert(ids.remove(at: from), at: to)
        LayoutStore.shared.setCustomOrder(ids)
        if sort != .custom { sort = .custom } else { reorder() }
    }

    func clickEmpty() {
        if editing { editing = false } else if Settings.shared.closeOnEmpty { onClose() }
    }

    var filtered: [AppItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let st = Settings.shared
        if q.isEmpty { return ordered.filter { $0.isFolder || !st.hidden.contains($0.id) } }
        return flat.filter { $0.name.localizedCaseInsensitiveContains(q) && (st.showHiddenInSearch || !st.hidden.contains($0.id)) }
    }
    var pageCount: Int { max(1, Int(ceil(Double(filtered.count) / Double(cols * rows)))) }

    func go(_ delta: Int) {
        let n = min(max(page + delta, 0), pageCount - 1)
        if n != page { withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) { page = n } }
    }
    func reset(goHome: Bool = true) {
        query = ""; if goHome { page = 0 }; dragOffset = 0
        editing = false; dragging = nil; dropTarget = nil
    }

    /// Finish a live drag. Page and offset animate together, so the dots follow immediately
    /// and a new swipe can start before the spring ends.
    func endDrag(commit dir: Int) {
        let target = page + dir
        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            if dir != 0, target >= 0, target < pageCount { page = target }
            dragOffset = 0
        }
    }
}

/// Native NSMenu on mouse-down, so press → drag → release selects an item like any macOS menu.
final class MenuItemAction: NSMenuItem {
    private var block: () -> Void = {}
    convenience init(_ title: String, symbol: String? = nil, key: String = "", checked: Bool = false, _ block: @escaping () -> Void) {
        self.init(title: title, action: #selector(run), keyEquivalent: key)
        self.block = block; target = self; state = checked ? .on : .off
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }
    @objc private func run() { block() }
}

final class MenuButtonView: NSView {
    var model: LauncherModel?
    override var intrinsicContentSize: NSSize { NSSize(width: 22, height: 22) }
    override func draw(_ r: NSRect) {
        let cfg = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        guard let img = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
        let tinted = NSImage(size: img.size, flipped: false) { rect in
            img.draw(in: rect); NSColor(white: 1, alpha: 0.6).set(); rect.fill(using: .sourceAtop); return true
        }
        tinted.draw(in: NSRect(x: (bounds.width - img.size.width) / 2, y: (bounds.height - img.size.height) / 2,
                               width: img.size.width, height: img.size.height))
    }
    override func mouseDown(with e: NSEvent) {
        guard let m = model else { return }
        let menu = NSMenu(); menu.autoenablesItems = false
        menu.addItem(MenuItemAction("Ajustes", symbol: "gearshape", key: ",") { m.onSettings() })
        menu.addItem(.separator())
        func sub(_ title: String, _ symbol: String, _ items: [NSMenuItem]) {
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            let sm = NSMenu(); sm.autoenablesItems = false; items.forEach(sm.addItem); it.submenu = sm; menu.addItem(it)
        }
        sub("Ordenar Por", "arrow.up.arrow.down", SortMode.allCases.map { s in MenuItemAction(s.title, checked: m.sort == s) { m.sort = s } })
        sub("Modo de exibição", "rectangle", DisplayMode.allCases.map { d in MenuItemAction(d.title, checked: Settings.shared.displayMode == d) { Settings.shared.displayMode = d } })
        sub("Sensibilidade da rolagem", "hand.draw", Sensitivity.allCases.map { v in MenuItemAction(v.title, checked: m.sensitivity == v) { m.sensitivity = v } })
        menu.addItem(.separator())
        sub("Layout", "square.grid.3x3", [
            MenuItemAction("Importar do Launchpad do sistema…", symbol: "square.and.arrow.down") { m.onClose(); LayoutTransfer.importLaunchpad(m) },
            MenuItemAction("Exportar backup…", symbol: "square.and.arrow.up") { m.onClose(); LayoutTransfer.exportBackup() },
            MenuItemAction("Importar backup…", symbol: "tray.and.arrow.down") { m.onClose(); LayoutTransfer.importBackup(m) },
            MenuItemAction("Organizar em pastas por categoria…", symbol: "folder.badge.gearshape") { m.onClose(); LayoutTransfer.organize(m) },
        ])
        menu.addItem(.separator())
        menu.addItem(MenuItemAction("Reiniciar", symbol: "arrow.clockwise") { m.onRestart() })
        menu.addItem(MenuItemAction("Sair", symbol: "power", key: "q") { m.onQuit() })
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.maxX - 6, y: -12), in: self)   // opens a bit below the button
    }
}

struct MenuButton: NSViewRepresentable {
    let model: LauncherModel
    func makeNSView(context: Context) -> MenuButtonView { let v = MenuButtonView(); v.model = model; return v }
    func updateNSView(_ v: MenuButtonView, context: Context) { v.model = model }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var st = Settings.shared
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            let gridW = geo.size.width * 0.875
            let top: CGFloat = 175 - 62 - 20            // first row sits ~175pt from the top
            let cellH = min(138, (geo.size.height - 66 - 118) / CGFloat(model.rows))
            ZStack {
                Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { model.clickEmpty() }
                HStack(spacing: 0) {                       // margens: parar o arraste aqui troca de página
                    DropZone(onClick: model.clickEmpty, onHover: { model.go(-1) }).frame(width: (geo.size.width - gridW) / 2)
                    Spacer(minLength: 0)
                    DropZone(onClick: model.clickEmpty, onHover: { model.go(1) }).frame(width: (geo.size.width - gridW) / 2)
                }
                VStack(spacing: 0) {
                    searchBar.padding(.top, 44)
                    PagesView(model: model, width: gridW, cellH: cellH).padding(.top, top - 44 - 6)
                    Spacer(minLength: 0)
                    dots.padding(.bottom, 74)
                }
                if let fid = model.openFolder, let folder = model.ordered.first(where: { $0.id == fid }) {
                    FolderOverlay(model: model, folder: folder)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
        .background(BackgroundView())
        .clipShape(RoundedRectangle(cornerRadius: st.displayMode == .window ? 26 : 0, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: st.displayMode == .window ? 26 : 0, style: .continuous)
            .stroke(.white.opacity(st.displayMode == .window ? 0.14 : 0), lineWidth: 1))
        .onAppear { focused = true }
        .onChange(of: model.query) { _ in model.page = 0 }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            TextField("Buscar", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(.white)
                .focused($focused)
                .onSubmit { if let f = model.filtered.first { model.onLaunch(f) } }
            MenuButton(model: model).frame(width: 22, height: 22)
        }
        .padding(.horizontal, 12).frame(width: 240, height: 38)
        .background(Capsule().fill(Color(white: 0.06)))
        .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
    }

    private var dots: some View { PageDots(model: model) }
}

/// Só os pontos; a cápsula aparece apenas enquanto o botão está pressionado sobre eles.
struct PageDots: View {
    @ObservedObject var model: LauncherModel
    @GestureState private var pressed = false

    var body: some View {
        let d: CGFloat = 7, gap: CGFloat = 10, padX: CGFloat = 14
        Group {
            if model.pageCount > 1 {
                HStack(spacing: gap) {
                    ForEach(0..<model.pageCount, id: \.self) { p in
                        Circle().fill(.white.opacity(p == model.page ? 0.95 : 0.3)).frame(width: d, height: d)
                    }
                }
                .padding(.horizontal, padX).frame(height: 26)
                .background(Capsule().fill(.white.opacity(pressed ? 0.14 : 0)))
                .contentShape(Capsule())
                // press and slide across the dots, like the iPhone home screen
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($pressed) { _, state, _ in state = true }
                    .onChanged { v in
                        let idx = Int(((v.location.x - padX + gap / 2) / (d + gap)).rounded(.down))
                        let p = min(max(idx, 0), model.pageCount - 1)
                        if p != model.page {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.95)) { model.page = p }
                        }
                    })
            }
        }.frame(height: 26)
    }
}

/// Only the visible page and its neighbours exist in the view tree, so paging stays cheap.
struct PagesView: View {
    @ObservedObject var model: LauncherModel
    let width: CGFloat
    let cellH: CGFloat

    var body: some View {
        let cols = model.cols, rows = model.rows
        let per = cols * rows
        let pg = min(model.page, model.pageCount - 1)
        let apps = model.filtered
        let cellW = width / CGFloat(cols)
        let icon = min(cellW * 0.5, cellH * 0.66)
        let h = cellH * CGFloat(rows)
        let _ = { model.stride = width + 120 }()
        ZStack(alignment: .topLeading) {
            ForEach(max(0, pg - 1)...min(model.pageCount - 1, pg + 1), id: \.self) { p in
                PageGrid(items: Array(apps.dropFirst(p * per).prefix(per)), cols: cols, rows: rows, cellW: cellW, cellH: cellH, icon: icon,
                         showNames: !Settings.shared.hideNames, model: model, selection: model.selection, editing: model.editing,
                         dragging: model.dragging, dropTarget: model.dropTarget)
                    .frame(width: width, height: h, alignment: .topLeading)
                    .offset(x: CGFloat(p - pg) * (width + 120) + model.dragOffset)
            }
        }
        .frame(width: width, height: h, alignment: .topLeading)
        .clipped()
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -80 { model.go(1) } else if v.translation.width > 80 { model.go(-1) }
        })
    }
}

struct PageGrid: View, Equatable {
    let items: [AppItem]
    let cols: Int, rows: Int
    let cellW: CGFloat, cellH: CGFloat, icon: CGFloat
    let showNames: Bool
    let model: LauncherModel
    let selection: Set<String>
    let editing: Bool
    let dragging: String?, dropTarget: String?
    static func == (a: PageGrid, b: PageGrid) -> Bool { a.editing == b.editing && a.dragging == b.dragging && a.dropTarget == b.dropTarget && a.selection == b.selection && a.items == b.items && a.cols == b.cols && a.rows == b.rows && a.showNames == b.showNames && a.cellW == b.cellW && a.cellH == b.cellH }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = r * cols + c
                        if i < items.count {
                            cell(items[i]).frame(width: cellW, height: cellH)
                        } else {
                            DropZone(onClick: model.clickEmpty, onDrop: { id in
                                if let last = items.last { model.move(id, to: last.bundleId) }
                            }).frame(width: cellW, height: cellH)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ item: AppItem) -> some View {
        let deletable = editing && Uninstaller.canUninstall(item) && item.bundleId != Bundle.main.bundleIdentifier
        return AppCell(item: item, size: icon, showName: showNames,
                       selected: selection.contains(item.bundleId) || dropTarget == item.bundleId,
                       editing: editing, deletable: deletable)
            .opacity(dragging == item.bundleId ? 0.3 : 1)
            .overlay(CellInteraction { v in
                let m = model
                v.item = item; v.iconSize = icon
                v.blocked = { m.openFolder != nil }
                v.onClick = { flags in
                    if m.editing { if item.isFolder { m.activate(item) } }
                    else if flags.contains(.command) { m.toggleSelect(item) }
                    else if !m.selection.isEmpty { m.selection = [] }       // clique simples só limpa a seleção
                    else { m.activate(item) }
                }
                v.onLongPress = { m.editing = true }
                v.onBadge = deletable ? { uninstall(item, m) } : nil
                v.onDragStart = { m.dragging = item.bundleId }
                v.onDragEnd = { m.dragging = nil; m.dropTarget = nil }
                v.onTarget = { on in
                    if on { m.dropTarget = item.bundleId } else if m.dropTarget == item.bundleId { m.dropTarget = nil }
                }
                v.onDrop = { m.drop($0, on: item.bundleId) }
                v.makeMenu = { menu(for: item, m) }
            })
    }

    private func menu(for item: AppItem, _ m: LauncherModel) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        func add(_ title: String, _ block: @escaping () -> Void) { menu.addItem(MenuItemAction(title, block)) }
        func folders(_ title: String, _ block: @escaping (String) -> Void) {
            guard !m.folderItems.isEmpty else { return }
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sm = NSMenu(); sm.autoenablesItems = false
            m.folderItems.forEach { f in sm.addItem(MenuItemAction(f.name) { block(f.id) }) }
            it.submenu = sm; menu.addItem(it)
        }
        if m.selection.count > 1 && m.selection.contains(item.bundleId) {
            add("Nova pasta com \(m.selection.count) apps") { m.folderFromSelection() }
            folders("Mover \(m.selection.count) apps para pasta") { m.moveSelection(toFolder: $0) }
            add("Ocultar \(m.selection.count) apps") { m.hideSelection() }
            add("Limpar seleção") { m.selection = [] }
            return menu
        }
        add(item.isFolder ? "Abrir pasta" : "Abrir") { m.activate(item) }
        if item.isFolder {
            add("Desfazer pasta") { m.ungroup(item) }
        } else {
            add("Nova pasta com este app") { m.newFolder(with: item) }
            folders("Mover para pasta") { m.move(item, toFolder: $0) }
            add("Mostrar no Finder") { m.onClose(); NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            add("Ocultar do LaunchGrid") { Settings.shared.hide(item.id) }
            if Uninstaller.canUninstall(item) { add("Desinstalar…") { uninstall(item, m) } }
        }
        return menu
    }

    private func uninstall(_ item: AppItem, _ m: LauncherModel) {
        m.onClose()
        DispatchQueue.main.async { Uninstaller.run(item) { NotificationCenter.default.post(name: .lgRescan, object: nil) } }
    }
}

struct AppCell: View {
    let item: AppItem
    let size: CGFloat
    var showName = true
    var selected = false
    var editing = false
    var deletable = false
    var body: some View {
        VStack(spacing: 9) {
            TimelineView(.animation(paused: !editing)) { t in       // tremor do modo de edição
                let phase = Double(abs(item.id.hashValue % 100)) / 16
                Image(nsImage: item.icon).resizable().interpolation(.high).frame(width: size, height: size)
                    .rotationEffect(.degrees(editing ? sin(t.date.timeIntervalSinceReferenceDate * 26 + phase) * 1.8 : 0))
            }
            .frame(width: size, height: size)
            .overlay(alignment: .topLeading) {
                if deletable {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.92)))
                        .offset(x: -7, y: -7)
                }
            }
            if showName {
                Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).truncationMode(.tail).frame(maxWidth: size * 1.9)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(selected ? 0.2 : 0)))
        .contentShape(Rectangle())
    }
}


enum FolderIcon {
    /// Ícone de pasta: placa translúcida com até 9 ícones em 3×3.
    static func make(_ icons: [NSImage]) -> NSImage {
        let side: CGFloat = 144
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            NSColor(white: 1, alpha: 0.18).setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 4, dy: 4), xRadius: 30, yRadius: 30).fill()
            let pad: CGFloat = 18, cell = (side - pad * 2) / 3
            for (i, ic) in icons.prefix(9).enumerated() {
                let x = pad + CGFloat(i % 3) * cell, y = side - pad - CGFloat(i / 3 + 1) * cell
                ic.draw(in: NSRect(x: x + 2, y: y + 2, width: cell - 4, height: cell - 4))
            }
            return true
        }
    }
}

struct FolderOverlay: View {
    @ObservedObject var model: LauncherModel
    let folder: AppItem
    @State private var name = ""
    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { withAnimation { model.openFolder = nil } }
            VStack(spacing: 18) {
                TextField("Nome da pasta", text: $name, onCommit: { model.rename(folder, to: name) })
                    .textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).frame(width: 260)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(130), spacing: 8), count: 4), spacing: 12) {
                    ForEach(folder.children) { app in
                        AppCell(item: app, size: 72)
                            .frame(width: 130, height: 120)
                            .overlay(CellInteraction { v in
                                let m = model
                                v.item = app; v.iconSize = 72
                                v.onClick = { _ in m.openFolder = nil; m.onLaunch(app) }
                                v.makeMenu = {
                                    let menu = NSMenu(); menu.autoenablesItems = false
                                    menu.addItem(MenuItemAction("Tirar da pasta") { m.takeOut(app) })
                                    return menu
                                }
                            })
                    }
                }
            }
            .padding(34)
            .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.ultraThinMaterial))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1))
            .onAppear { name = folder.name }
            .onDisappear { if name != folder.name { model.rename(folder, to: name) } }
        }
    }
}
