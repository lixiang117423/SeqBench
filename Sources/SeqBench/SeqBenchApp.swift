import AppKit
import SwiftUI
import SeqBenchCore

/// macOS 应用委托：确保独立启动时正常激活窗口、透明融合标题栏并支持 Finder 打开文件
final class SeqBenchAppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)? {
        didSet {
            guard let handler = onOpenURLs, !pendingURLs.isEmpty else { return }
            let queued = pendingURLs
            pendingURLs.removeAll()
            handler(queued)
        }
    }
    var onTriggerFind: (() -> Void)?
    var onTriggerCopy: (() -> Bool)?
    var onTriggerPaste: (() -> Bool)?
    var onWillTerminate: (() -> Void)?
    private var pendingURLs: [URL] = []
    private var recentOpenTimestamps: [String: Date] = [:]
    private var windowObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            self.configureVisibleWindows()
        }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeMainNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.configureVisibleWindows()
        }
        // 全局键盘监听：同时支持 Ctrl+F / Ctrl+C / Ctrl+V 与非输入框状态下的 ⌘C / ⌘V
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = event.charactersIgnoringModifiers?.lowercased()
            let isTextEditorFocused = (NSApp.keyWindow?.firstResponder is NSTextView)

            if key == "f" && flags == .control {
                DispatchQueue.main.async {
                    self.onTriggerFind?()
                }
                return nil
            }

            if key == "c" && flags == .control {
                if isTextEditorFocused {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                    return nil
                }
                if self.onTriggerCopy?() == true {
                    return nil
                }
                return event
            }

            if key == "v" && flags == .control {
                if isTextEditorFocused {
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                    return nil
                }
                if self.onTriggerPaste?() == true {
                    return nil
                }
                return event
            }

            if !isTextEditorFocused && flags == .command {
                if key == "c", self.onTriggerCopy?() == true {
                    return nil
                }
                if key == "v", self.onTriggerPaste?() == true {
                    return nil
                }
            }

            return event
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }

    deinit {
        if let obs = windowObserver { NotificationCenter.default.removeObserver(obs) }
        if let mon = keyMonitor { NSEvent.removeMonitor(mon) }
    }

    private func configureVisibleWindows() {
        for window in NSApp.windows {
            window.titlebarSeparatorStyle = .none
            window.titlebarAppearsTransparent = true
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let now = Date()
        var uniqueURLs: [URL] = []
        var seenInBatch: Set<String> = []
        for url in urls {
            let key = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard seenInBatch.insert(key).inserted else { continue }
            if let last = recentOpenTimestamps[key], now.timeIntervalSince(last) < 1.0 {
                continue
            }
            recentOpenTimestamps[key] = now
            uniqueURLs.append(url)
        }
        guard !uniqueURLs.isEmpty else { return }
        if let handler = onOpenURLs {
            handler(uniqueURLs)
        } else {
            pendingURLs.append(contentsOf: uniqueURLs)
        }
    }
}

@main
struct SeqBenchApp: App {
    @NSApplicationDelegateAdaptor(SeqBenchAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        Window("SeqBench", id: "main") {
            ContentView(viewModel: viewModel)
                .onAppear {
                    appDelegate.onOpenURLs = { urls in
                        Task { @MainActor in
                            viewModel.importFiles(urls)
                        }
                    }
                    appDelegate.onTriggerFind = {
                        Task { @MainActor in
                            viewModel.triggerFindInWorkspace()
                        }
                    }
                    appDelegate.onTriggerCopy = {
                        MainActor.assumeIsolated {
                            viewModel.copyCurrentContext()
                        }
                    }
                    appDelegate.onTriggerPaste = {
                        MainActor.assumeIsolated {
                            viewModel.pasteFromClipboard()
                        }
                    }
                    appDelegate.onWillTerminate = {
                        MainActor.assumeIsolated {
                            viewModel.flushAutoSaveSync()
                        }
                    }
                }
        }
        .defaultSize(width: 1280, height: 820)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(viewModel.t("新建空白工作区", "New Empty Workspace")) {
                    viewModel.requestNewEmptyWorkspace()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(viewModel.t("打开工作区 (.seqbench)...", "Open Workspace (.seqbench)...")) {
                    viewModel.openWorkspacePanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Menu(viewModel.t("最近打开的工作区", "Open Recent Workspace")) {
                    if viewModel.recentWorkspaces.isEmpty {
                        Text(viewModel.t("暂无记录", "No Recent Workspaces"))
                    } else {
                        ForEach(viewModel.recentWorkspaces) { item in
                            Button("\(item.name) (\(item.sequenceCount) seqs)") {
                                viewModel.loadWorkspace(from: URL(fileURLWithPath: item.path))
                            }
                        }
                    }
                }

                Divider()

                Button(viewModel.t("保存工作区", "Save Workspace")) {
                    viewModel.saveWorkspace()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!viewModel.hasWorkspaceContent)

                Button(viewModel.t("另存为工作区...", "Save Workspace As...")) {
                    viewModel.saveWorkspaceAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!viewModel.hasWorkspaceContent)

                Divider()

                Button(viewModel.t("打开序列 / 进化树文件...", "Open Sequence / Tree Files...")) {
                    viewModel.openFilesPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(viewModel.t("粘贴 FASTA / 序列文本...", "Paste FASTA / Sequences...")) {
                    viewModel.showPasteSheet = true
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                Button(viewModel.t("载入合成 DNA 示例数据（8 条）", "Load Synthetic DNA Demo (8 seqs)")) {
                    viewModel.loadDemoDataset(protein: false)
                }
                Button(viewModel.t("载入合成蛋白示例数据（6 条）", "Load Synthetic Protein Demo (6 seqs)")) {
                    viewModel.loadDemoDataset(protein: true)
                }
            }

            CommandGroup(after: .textEditing) {
                Button(viewModel.t("查找序列...", "Find Sequence...")) {
                    viewModel.triggerFindInWorkspace()
                }
                .keyboardShortcut("f", modifiers: .command)
            }

            CommandMenu(viewModel.t("分析", "Analysis")) {
                Button(viewModel.t("运行多序列比对...", "Run Multiple Sequence Alignment...")) {
                    viewModel.openAlignmentDialog()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(viewModel.sequences.count < 2 || viewModel.isRunningJob)

                Button(viewModel.t("构建系统发育树...", "Build Phylogenetic Tree...")) {
                    viewModel.openTreeDialog()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(viewModel.alignments.isEmpty || viewModel.isRunningJob)
            }

            CommandGroup(after: .sidebar) {
                Button(viewModel.t("显示 / 隐藏左侧检查器", "Toggle Left Inspector")) {
                    viewModel.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button(viewModel.t("显示 / 隐藏右侧文件栏", "Toggle Right File Sidebar")) {
                    viewModel.showFileSidebar.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Divider()

                Menu(viewModel.t("界面语言 (Language)", "Language (语言)")) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            viewModel.language = lang
                        } label: {
                            if viewModel.language == lang {
                                Text("✓ \(lang.displayName)")
                            } else {
                                Text(lang.displayName)
                            }
                        }
                    }
                }
            }
        }

        Settings {
            SettingsView(viewModel: viewModel)
        }
    }
}
