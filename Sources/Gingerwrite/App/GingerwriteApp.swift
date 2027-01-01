import AppKit
import CoreText
import SwiftUI

@main
struct GingerwriteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()
    @AppStorage("appearance") private var appearance = "system"
    init() { FontRegistration.register() }
    var body: some Scene {
        Window("Gingerwrite", id: "main") {
            MainView(model: model, editor: model.editor)
                .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
                .task {
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
                        return
                    }
                    delegate.model = model
                    await model.start()
                }
        }
        .defaultSize(width: 1400, height: 850)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Novel…") { model.presentNewNovel() }
                    .keyboardShortcut("n")
                    .disabled(!model.canEdit)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { Task { _ = await model.editor.flush() } }.keyboardShortcut("s")
                Button("Export Novel as Text…") { model.exportNovel() }.disabled(model.novel == nil)
                Button("Export Current Buffer…") { model.exportBuffer() }.disabled(
                    model.editor.chapter == nil)
                Divider()
                Button("Back Up Library…") { model.backup() }
                Button("Restore Library…") { model.restore() }
            }
            CommandGroup(after: .textEditing) {
                Button("Find in Chapter…") {
                    let item = NSMenuItem()
                    item.tag = NSTextFinder.Action.showFindInterface.rawValue
                    NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)), to: nil, from: item)
                }.keyboardShortcut("f")
            }
            CommandGroup(after: .sidebar) {
                Button("Previous Chapter") { model.adjacentChapter(-1) }.keyboardShortcut(
                    .upArrow, modifiers: [.command, .option])
                Button("Next Chapter") { model.adjacentChapter(1) }.keyboardShortcut(
                    .downArrow, modifiers: [.command, .option])
                Button(model.focusMode ? "Leave Focus Mode" : "Focus Mode") { model.focusMode.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }
        Settings {
            PreferencesView().font(.system(size: 13)).padding(24).frame(width: 420)
                .tint(EditorialTheme.accent)
                .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
        }
    }
}

enum FontRegistration {
    static let bundledFonts = [
        "Spectral-Regular",
        "Spectral-Italic",
        "Spectral-Medium",
        "Spectral-SemiBold",
    ]

    static func register() {
        #if SWIFT_PACKAGE
            let resourceBundle = Bundle.module
        #else
            let resourceBundle = Bundle.main
        #endif
        for name in bundledFonts {
            if let url = resourceBundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var terminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        guard !terminating, !model.busy else { return .terminateCancel }
        terminating = true
        model.busy = true
        Task {
            let saved = await model.editor.flush()
            if saved {
                do { try await model.store.automaticBackup() } catch {
                    model.errorMessage = "Backup failed: \(error.localizedDescription)"
                }
            } else {
                model.errorMessage =
                    model.editor.errorMessage
                    ?? "Finish text composition before quitting. Your writing remains open."
            }
            terminating = false
            model.busy = false
            sender.reply(toApplicationShouldTerminate: saved)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct PreferencesView: View {
    @AppStorage("appearance") var appearance = "system"
    @AppStorage("writingSize") var writingSize = EditorTypography.defaultPointSize
    @AppStorage("spelling") var spelling = true
    @AppStorage("correction") var correction = false
    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            Slider(value: $writingSize, in: 12...30, step: 1) { Text("Writing size: \(Int(writingSize))") }
            Toggle("Check spelling while typing", isOn: $spelling)
            Toggle("Automatically correct spelling", isOn: $correction)
            Text(
                "Automatic correction is optional. Writing Tools, predictive completion, smart quotes, and automatic substitutions are disabled."
            )
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}
