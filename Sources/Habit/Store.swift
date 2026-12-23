import AppKit
import Combine
import SwiftUI

enum Palette {
    // Habits store an index into this list, so only append; each slot keeps the
    // hue it had originally (purple → fuchsia, indigo → violet, mint → lime).
    static let colors: [Color] = [
        hex(0x3B82F6), //  0 blue
        hex(0x22C55E), //  1 green
        hex(0xF97316), //  2 orange
        hex(0xEC4899), //  3 pink
        hex(0xD946EF), //  4 fuchsia
        hex(0x14B8A6), //  5 teal
        hex(0xEF4444), //  6 red
        hex(0x8B5CF6), //  7 violet
        hex(0x84CC16), //  8 lime
        hex(0xEAB308), //  9 yellow
        hex(0x0EA5E9), // 10 sky
        hex(0x64748B), // 11 slate
    ]

    /// Indices in rainbow order, for the picker and for new habits.
    static let order = [6, 2, 9, 8, 1, 5, 10, 0, 7, 4, 3, 11]

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255,
              green: Double((v >> 8) & 0xFF) / 255,
              blue: Double(v & 0xFF) / 255)
    }
}

struct HabitItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var colorIndex: Int?
    /// First day the habit exists (yyyy-MM-dd). Earlier days never show it.
    var startDate: String?
    /// Day it was archived. From then on it's hidden, but earlier days keep it.
    var archivedOn: String?
    /// Free-form Markdown (a plan, a checklist, cues) shown in the row's dropdown.
    var notes: String?

    var color: Color { Palette.colors[(colorIndex ?? 0) % Palette.colors.count] }
}

private struct Snapshot: Codable {
    var habits: [HabitItem]
    var done: [String: Set<UUID>]
}

final class Store: ObservableObject {
    @Published private var all: [HabitItem] = []
    @Published private var done: [String: Set<UUID>] = [:]

    /// Habits you currently have (not archived).
    var habits: [HabitItem] { all.filter { $0.archivedOn == nil } }
    var archived: [HabitItem] { all.filter { $0.archivedOn != nil } }

    /// Habits that existed on `date`: started on or before it, not yet archived.
    func habits(on date: Date) -> [HabitItem] {
        let k = Self.key(date)
        return all.filter { h in
            (h.startDate ?? "0000-00-00") <= k && (h.archivedOn.map { k < $0 } ?? true)
        }
    }

    // MARK: Files

    static let directory: URL = {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Habit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private let fileURL = Store.directory.appendingPathComponent("data.json")
    private let backupDir = Store.directory.appendingPathComponent("Backups", isDirectory: true)

    init() {
        backupIfNeeded()
        load()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.updateBadge() }
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.updateBadge() }
        updateBadge()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            // Unreadable file: set it aside instead of overwriting it later.
            let aside = Store.directory.appendingPathComponent("data-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            return
        }
        all = snap.habits
        done = snap.done
        // Fill in anything older data lacks.
        var changed = false
        for i in all.indices {
            if all[i].colorIndex == nil {
                all[i].colorIndex = i % Palette.colors.count
                changed = true
            }
            if all[i].startDate == nil {
                // Earliest day it was ticked, otherwise today.
                let id = all[i].id
                all[i].startDate = done.filter { $0.value.contains(id) }.keys.min() ?? Self.key(.now)
                changed = true
            }
        }
        if changed { save() }
    }

    /// One copy of the data file per day, newest 14 kept.
    private func backupIfNeeded() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let target = backupDir.appendingPathComponent("data-\(Self.key(.now)).json")
        if !fm.fileExists(atPath: target.path) {
            try? fm.copyItem(at: fileURL, to: target)
        }
        let backups = ((try? fm.contentsOfDirectory(atPath: backupDir.path)) ?? [])
            .filter { $0.hasPrefix("data-") && $0.hasSuffix(".json") }
            .sorted()
        for old in backups.dropLast(14) {
            try? fm.removeItem(at: backupDir.appendingPathComponent(old))
        }
    }

    static func revealDataInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([directory.appendingPathComponent("data.json")])
    }

    // MARK: Habits

    func add(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let used = Set(habits.compactMap(\.colorIndex))
        let color = Palette.order.first { !used.contains($0) } ?? Palette.order[habits.count % Palette.order.count]
        all.append(HabitItem(name: trimmed, colorIndex: color, startDate: Self.key(.now)))
        save()
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].name = name
        save()
    }

    func setNotes(_ id: UUID, to text: String) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].notes = text.isEmpty ? nil : text
        save()
    }

    func setColor(_ id: UUID, to index: Int) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].colorIndex = index
        save()
    }

    func archive(_ id: UUID) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].archivedOn = Self.key(.now)
        save()
    }

    func restore(_ id: UUID) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].archivedOn = nil
        save()
    }

    func deleteForever(_ id: UUID) {
        all.removeAll { $0.id == id }
        for key in done.keys { done[key]?.remove(id) }
        save()
    }

    /// Reorders the visible habits; archived ones keep their slots.
    func move(from: Int, to: Int) {
        var active = habits
        guard from != to, active.indices.contains(from), active.indices.contains(to) else { return }
        active.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        var next = active.makeIterator()
        for i in all.indices where all[i].archivedOn == nil {
            all[i] = next.next()!
        }
        save()
    }

    /// Consecutive days done, ending today (or yesterday if today isn't done yet).
    func streak(for id: UUID) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: .now)
        if !isDone(id, on: day) { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while isDone(id, on: day), count < 3650 {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    // MARK: Completions

    func isDone(_ id: UUID, on date: Date) -> Bool {
        done[Self.key(date)]?.contains(id) ?? false
    }

    func set(_ id: UUID, done value: Bool, on date: Date) {
        let k = Self.key(date)
        if value { done[k, default: []].insert(id) } else { done[k]?.remove(id) }
        if done[k]?.isEmpty == true { done[k] = nil }
        save()
    }

    /// Completed count among the habits that existed on that day.
    func completedCount(on date: Date) -> Int {
        guard let set = done[Self.key(date)] else { return 0 }
        return habits(on: date).reduce(0) { $0 + (set.contains($1.id) ? 1 : 0) }
    }

    // MARK: Persistence

    private static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private func save() {
        let snap = Snapshot(habits: all, done: done)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
        updateBadge()
    }

    /// Dock badge: habits still to do today.
    func updateBadge() {
        let today = habits(on: .now)
        let left = today.count - completedCount(on: .now)
        NSApplication.shared.dockTile.badgeLabel = (!today.isEmpty && left > 0) ? "\(left)" : nil
    }
}

/// View-level UI state (kept in an ObservableObject because the SwiftUI
/// property-wrapper macros such as @State need the full Xcode toolchain).
final class UIState: ObservableObject {
    @Published var selected = Calendar.current.startOfDay(for: .now)
    @Published var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @Published var newName = ""
    @Published var dragID: UUID?
    @Published var dragFrom = 0
    @Published var dragOffset: CGFloat = 0
    @Published var pickerHabit: UUID?
    @Published var editing = false
    /// Tab and open dropdowns are remembered between launches.
    @Published var showNotes = UserDefaults.standard.bool(forKey: "showNotes") {
        didSet {
            UserDefaults.standard.set(showNotes, forKey: "showNotes")
            justOpened = nil
        }
    }
    @Published var expanded: Set<UUID> = Set(
        (UserDefaults.standard.stringArray(forKey: "expandedHabits") ?? []).compactMap(UUID.init)
    ) {
        didSet { UserDefaults.standard.set(expanded.map(\.uuidString), forKey: "expandedHabits") }
    }
    /// The habit whose dropdown the user just opened (so it takes focus), as opposed to one restored at launch.
    @Published var justOpened: UUID?
    @Published var undoID: UUID?
    @Published var undoName = ""
    private var undoTask: DispatchWorkItem?
    private var lastToday = Calendar.current.startOfDay(for: .now)

    init() {
        // Roll forward when midnight passes, or when the app wakes after the date changed.
        let roll: (Notification) -> Void = { [weak self] _ in self?.rollOverIfNeeded() }
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: roll)
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: roll)
    }

    /// If the user was viewing "today" when the day changed, move to the new today.
    private func rollOverIfNeeded() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        guard today != lastToday else { return }
        let wasViewingToday = selected == lastToday
        lastToday = today
        if wasViewingToday { goToday() }
    }

    func goToday() {
        let cal = Calendar.current
        selected = cal.startOfDay(for: .now)
        month = cal.dateInterval(of: .month, for: .now)!.start
    }

    func shiftDay(by days: Int) {
        let cal = Calendar.current
        selected = cal.date(byAdding: .day, value: days, to: selected)!
        month = cal.dateInterval(of: .month, for: selected)!.start
    }

    /// Archives a habit and offers an Undo for a few seconds.
    func archive(_ habit: HabitItem, store: Store) {
        store.archive(habit.id)
        undoID = habit.id
        undoName = habit.name.isEmpty ? "Untitled" : habit.name
        undoTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.undoID = nil }
        undoTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: task)
    }

    func undoArchive(store: Store) {
        if let id = undoID { store.restore(id) }
        undoID = nil
        undoTask?.cancel()
    }
}
