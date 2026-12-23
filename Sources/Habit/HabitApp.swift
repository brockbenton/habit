import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct HabitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    @StateObject private var ui = UIState()
    @StateObject private var notes = NoteStore()
    @StateObject private var updater = Updater()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(ui)
                .environmentObject(notes)
                .environmentObject(updater)
                .frame(minWidth: 340, minHeight: 620)
        }
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 380, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates\u{2026}") { updater.checkManually() }
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Todo File\u{2026}") { notes.chooseFile(); ui.showNotes = true }
                    .keyboardShortcut("o")
                Button("Show Todo File in Finder") { notes.revealInFinder() }
                Button("Show Data in Finder") { Store.revealDataInFinder() }
            }
            CommandMenu("View") {
                Button("Habits") { ui.showNotes = false }
                    .keyboardShortcut("1")
                Button("Notes") { ui.showNotes = true }
                    .keyboardShortcut("2")
            }
            CommandMenu("Go") {
                Button("Today") { ui.goToday() }
                    .keyboardShortcut("t")
                Button("Previous Month") {
                    ui.month = Calendar.current.date(byAdding: .month, value: -1, to: ui.month)!
                }
                .keyboardShortcut("[")
                Button("Next Month") {
                    ui.month = Calendar.current.date(byAdding: .month, value: 1, to: ui.month)!
                }
                .keyboardShortcut("]")
            }
        }
    }
}
