import SwiftUI
import ServiceManagement

enum SettingsWindow {
    static var window: NSWindow?
    static func show(model: LauncherModel) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 660),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(white: 0.11, alpha: 1)
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct Card<C: View>: View {
    @ViewBuilder var content: () -> C
    var body: some View {
        VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
    }
}
private struct Row<C: View>: View {
    let title: String
    var sub: String? = nil
    @ViewBuilder var content: () -> C
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            content()
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }
}
private struct Header: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).padding(.top, 8).padding(.leading, 4) }
}
private struct Sep: View { var body: some View { Divider().opacity(0.35).padding(.leading, 14) } }

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var st = Settings.shared
    @State private var tab = 0
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var recording = false
    @State private var monitor: Any?
    @State private var selFolder: String?
    @State private var selHidden: String?

    private let tabs: [(String, String)] = [("Geral", "gearshape"), ("Interface", "atom"), ("Aplicativos", "app.dashed"),
                                             ("Avançado", "slider.horizontal.3"), ("Sobre", "info.circle")]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(0..<tabs.count, id: \.self) { i in
                    Button { tab = i } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tabs[i].1).font(.system(size: 18))
                            Text(tabs[i].0).font(.system(size: 11))
                        }
                        .foregroundStyle(tab == i ? Color.accentColor : Color.white.opacity(0.6))
                        .frame(width: 92, height: 52)
                        .background(RoundedRectangle(cornerRadius: 8).fill(tab == i ? Color.white.opacity(0.08) : .clear))
                    }.buttonStyle(.plain)
                }
            }.padding(.top, 30).padding(.bottom, 10)
            Divider().opacity(0.4)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch tab {
                    case 0: general
                    case 1: interface
                    case 2: apps
                    case 3: advanced
                    default: about
                    }
                }.padding(18)
            }
        }
        .frame(width: 540, height: 660)
        .preferredColorScheme(.dark)
    }

    // MARK: Geral
    private var general: some View {
        Group {
            Header("Iniciar")
            Card {
                Row(title: "Iniciar ao fazer login") {
                    Toggle("", isOn: Binding(get: { login }, set: { v in
                        login = v
                        if v { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                    })).toggleStyle(.switch).labelsHidden()
                }
                Sep()
                Row(title: "Atalho", sub: "Combinação de teclas que abre e fecha o LaunchGrid") {
                    HStack(spacing: 6) {
                        Button(recording ? "Digite o atalho…" : st.hotkeyText) { startRecording() }
                        if st.hotkeyCode >= 0 && !recording {
                            Button { st.hotkeyCode = -1; st.hotkeyMods = 0; st.hotkeyLabel = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                }
                Sep()
                Row(title: "Tecla F4 / botão da Touch Bar", sub: "Abre o LaunchGrid com a tecla Launchpad (precisa de Acessibilidade)") {
                    Toggle("", isOn: $st.interceptF4).toggleStyle(.switch).labelsHidden()
                }
                Sep()
                Row(title: "Hot corner", sub: "Encoste o cursor no canto para abrir/fechar") {
                    Picker("", selection: $st.hotCorner) { ForEach(Corner.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .labelsHidden().frame(width: 170)
                }
                if st.hotCorner != .off {
                    Sep()
                    Row(title: "Tecla do hot corner", sub: "Exige segurar esta tecla (evita disparos acidentais)") {
                        Picker("", selection: $st.hotCornerMod) { ForEach(CornerMod.allCases, id: \.self) { Text($0.title).tag($0) } }
                            .labelsHidden().frame(width: 170)
                    }
                }
                Sep()
                Row(title: "Pinça no trackpad", sub: "Pinça para dentro abre, abrir os dedos fecha (precisa de Acessibilidade; desative o gesto do Launchpad do sistema se conflitar)") {
                    Picker("", selection: $st.pinchFingers) { ForEach(PinchFingers.options, id: \.0) { Text($0.1).tag($0.0) } }
                        .labelsHidden().frame(width: 170)
                }
            }
            Header("Aparência")
            Card {
                Row(title: "Ícone da Barra de Menus", sub: "Mostra um ícone na barra de menus para abrir o LaunchGrid") {
                    Toggle("", isOn: $st.menuBarIcon).toggleStyle(.switch).labelsHidden()
                }
                Sep()
                Row(title: "Mostrar ícone no Dock", sub: "Mantém o LaunchGrid no Dock para acesso rápido") {
                    Toggle("", isOn: $st.dockIcon).toggleStyle(.switch).labelsHidden()
                }
            }
            Text("Dica: clique com o botão direito em um app para abrir, mostrar no Finder, ocultar ou mover para o Lixo.")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    private func startRecording() {
        if recording { return }
        recording = true; st.recordingHotkey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            let fKeys: [UInt16: String] = [122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
                                           101: "F9", 109: "F10", 103: "F11", 111: "F12"]
            func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; recording = false; st.recordingHotkey = false }
            if e.keyCode == 53 { stop(); return nil }
            if e.keyCode == 51 { st.hotkeyCode = -1; st.hotkeyMods = 0; st.hotkeyLabel = ""; stop(); return nil }
            if mods.isEmpty && fKeys[e.keyCode] == nil { return nil }       // need a modifier (or an F key)
            st.hotkeyLabel = fKeys[e.keyCode] ?? (e.keyCode == 49 ? "Espaço" : (e.charactersIgnoringModifiers ?? "?").uppercased())
            st.hotkeyCode = Int(e.keyCode); st.hotkeyMods = Int(mods.rawValue)
            stop(); return nil
        }
    }

    // MARK: Interface
    private var interface: some View {
        Group {
            Card {
                Row(title: "Modo de exibição") {
                    Picker("", selection: $st.displayMode) { ForEach(DisplayMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 190)
                }
                Sep()
                Row(title: "Ocultar o Dock", sub: "Cobre o Dock enquanto o LaunchGrid está aberto") {
                    Toggle("", isOn: $st.hideDock).toggleStyle(.switch).labelsHidden()
                }
            }
            Header("Layout")
            Card {
                Row(title: "Ordenar Por") {
                    Picker("", selection: $model.sort) { ForEach(SortMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .labelsHidden().fixedSize()
                }
                Sep()
                Row(title: "Grade de Ícones", sub: "Colunas × linhas por página") {
                    HStack(spacing: 6) {
                        Stepper(value: $st.cols, in: 3...12) { Text("\(st.cols)").frame(width: 22, alignment: .trailing) }
                        Text("×").foregroundStyle(.secondary)
                        Stepper(value: $st.rows, in: 2...8) { Text("\(st.rows)").frame(width: 22, alignment: .trailing) }
                    }
                }
                Sep()
                Row(title: "Sensibilidade da rolagem", sub: "Quanto você precisa arrastar no trackpad para trocar de página") {
                    Picker("", selection: $model.sensitivity) { ForEach(Sensitivity.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 190)
                }
                Sep()
                Row(title: "Ocultar nomes") { Toggle("", isOn: $st.hideNames).toggleStyle(.switch).labelsHidden() }
            }
            Header("Fundo")
            Card {
                Row(title: "Tipo") {
                    Picker("", selection: $st.background) { ForEach(BackgroundKind.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .labelsHidden().fixedSize()
                }
                Sep()
                Row(title: "Imagem Desfocada", sub: st.background == .image ? nil : "Disponível com o tipo “Imagem de Fundo”") {
                    Slider(value: $st.blur, in: 0...1).frame(width: 200).disabled(st.background != .image)
                }
            }
        }
    }

    // MARK: Aplicativos
    private var apps: some View {
        Group {
            Header("Fonte de Aplicativos")
            Card {
                folderRow("Aplicativos", "Local padrão (/Applications, Sistema, Utilitários)", nil)
                ForEach(st.extraFolders, id: \.self) { f in Sep(); folderRow((f as NSString).lastPathComponent, f, f) }
                Sep()
                HStack(spacing: 14) {
                    Button { addFolder() } label: { Image(systemName: "plus") }.buttonStyle(.plain)
                    Button { if let s = selFolder { st.extraFolders.removeAll { $0 == s }; selFolder = nil } } label: { Image(systemName: "minus") }
                        .buttonStyle(.plain).disabled(selFolder == nil)
                    Spacer()
                }.padding(.horizontal, 14).padding(.vertical, 8).foregroundStyle(.secondary)
            }
            Header("Aplicativos Ocultos")
            Card {
                Row(title: "Mostrar apps ocultos na pesquisa") { Toggle("", isOn: $st.showHiddenInSearch).toggleStyle(.switch).labelsHidden() }
            }
            Card {
                if st.hidden.isEmpty {
                    VStack(spacing: 6) {
                        Text("Sem Aplicativos").font(.system(size: 13, weight: .medium))
                        Text("Clique com o botão direito para ocultar um aplicativo").font(.system(size: 11)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 130)
                } else {
                    ForEach(st.hidden, id: \.self) { p in
                        HStack {
                            Text(((p as NSString).lastPathComponent as NSString).deletingPathExtension).font(.system(size: 13))
                            Spacer()
                            Button("Reexibir") { st.unhide(p) }
                        }.padding(.horizontal, 14).padding(.vertical, 8)
                        if p != st.hidden.last { Sep() }
                    }
                }
            }
        }
    }

    private func folderRow(_ title: String, _ sub: String, _ path: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill").foregroundStyle(Color.accentColor).font(.system(size: 22))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13))
                Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(path != nil && selFolder == path ? Color.white.opacity(0.1) : .clear)
        .contentShape(Rectangle())
        .onTapGesture { if path != nil { selFolder = path } }
    }

    private func addFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.prompt = "Adicionar"
        if p.runModal() == .OK, let u = p.url, !st.extraFolders.contains(u.path) { st.extraFolders.append(u.path) }
    }

    // MARK: Avançado
    private var advanced: some View {
        Group {
            Header("Comportamento")
            Card {
                Row(title: "Exibir LaunchGrid em") {
                    Picker("", selection: $st.showOn) { ForEach(ShowOn.allCases, id: \.self) { Text($0.title).tag($0) } }
                        .labelsHidden().fixedSize()
                }
                Sep()
                Row(title: "Voltar à página principal", sub: "Abrir na primeira página ou de onde parou") {
                    Picker("", selection: $st.homeMinutes) { ForEach(Settings.homeOptions, id: \.0) { Text($0.1).tag($0.0) } }
                        .labelsHidden().fixedSize()
                }
                Sep()
                Row(title: "Fechar ao clicar em uma área vazia") { Toggle("", isOn: $st.closeOnEmpty).toggleStyle(.switch).labelsHidden() }
            }
            Header("Dados")
            Card {
                Row(title: "Backup das configurações", sub: "Importe ou exporte suas configurações") {
                    HStack { Button("Importar") { importSettings() }; Button("Exportar") { exportSettings() } }
                }
                Sep()
                Row(title: "Restaurar padrão", sub: "Volta todas as configurações ao original e reinicia o app") {
                    Button("Restaurar padrão") { st.resetAll(); model.onRestart() }.foregroundStyle(.red)
                }
            }
            Header("Diagnóstico")
            Card { Row(title: "Registros") { Button("Exportar") { exportLog() } } }
        }
    }

    private func exportSettings() {
        let p = NSSavePanel(); p.nameFieldStringValue = "LaunchGrid-ajustes.plist"
        if p.runModal() == .OK, let u = p.url, let d = st.exportData() { try? d.write(to: u) }
    }
    private func importSettings() {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false
        if p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u), st.importData(d) { model.onRestart() }
    }
    private func exportLog() {
        let src = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/LaunchGrid.log")
        let p = NSSavePanel(); p.nameFieldStringValue = "LaunchGrid.log"
        if p.runModal() == .OK, let u = p.url { try? FileManager.default.removeItem(at: u); try? FileManager.default.copyItem(at: src, to: u) }
    }

    // MARK: Sobre
    private var about: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.3x3.fill").font(.system(size: 54)).foregroundStyle(Color.accentColor).padding(.top, 30)
            Text("LaunchGrid").font(.system(size: 22, weight: .semibold))
            Text("Versão \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Text("Um launcher de apps em grade para o macOS, aberto pela tecla Launchpad, pelo botão da Touch Bar ou por um atalho.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 10).padding(.horizontal, 30)
        }.frame(maxWidth: .infinity)
    }
}
