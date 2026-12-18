import SwiftUI

@main
struct DualScanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        Window("Dual Scan", id: "main") {
            MainView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 720)
                .task {
                    model.start()
                    if let dir = SelfTest.outputDir { await SelfTest.run(model, to: dir) }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
            // ⌘C, ⌘V and ⌘Z work on the correction when you aren't typing (Keyboard.swift).
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Copy Correction") { model.perform(.copy) }.disabled(model.selected.display == nil)
                Button("Paste Correction") { model.perform(.paste) }.disabled(model.copiedEdit == nil || model.editTargets.isEmpty)
            }
            CommandGroup(after: .newItem) {
                Button("Export") { model.perform(.export) }.keyboardShortcut("e", modifiers: .command)
                Button("Eject Film Holder") { model.perform(.eject) }.keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!model.holderIn || !model.canPreview)
                Button("Show Scans Folder") { model.revealFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()
    }

    /// A downloaded update goes in place when the app quits, so the next start is the new version.
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Updater.shared.install(relaunch: false) }
    }
}
