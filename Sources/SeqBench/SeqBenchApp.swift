import AppKit
import SwiftUI
import SeqBenchCore

/// macOS 应用委托：确保独立启动时正常激活窗口、透明融合标题栏并支持 Finder 打开文件
final class SeqBenchAppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?
    private var windowObserver: NSObjectProtocol?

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
    }

    private func configureVisibleWindows() {
        for window in NSApp.windows {
            window.titlebarSeparatorStyle = .none
            window.titlebarAppearsTransparent = true
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        onOpenURLs?(urls)
    }
}

@main
struct SeqBenchApp: App {
    @NSApplicationDelegateAdaptor(SeqBenchAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("SeqBench") {
            ContentView(viewModel: viewModel)
                .onAppear {
                    appDelegate.onOpenURLs = { urls in
                        Task { @MainActor in
                            viewModel.importFiles(urls)
                        }
                    }
                }
        }
        .defaultSize(width: 1280, height: 820)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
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
                Button(viewModel.t("显示 / 隐藏右侧检查器", "Toggle Inspector")) {
                    viewModel.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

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
