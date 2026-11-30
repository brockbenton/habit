import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct HabitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    @StateObject private var ui = UIState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(ui)
                .frame(minWidth: 340, minHeight: 620)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 380, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Show Data in Finder") { Store.revealDataInFinder() }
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
