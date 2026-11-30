import Foundation
import Combine
import SwiftUI

enum Palette {
    static let colors: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .red, .indigo, .mint, .yellow]
}

struct HabitItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var colorIndex: Int?

    var color: Color { Palette.colors[(colorIndex ?? 0) % Palette.colors.count] }
}

private struct Snapshot: Codable {
    var habits: [HabitItem]
    var done: [String: Set<UUID>]
}

final class Store: ObservableObject {
    @Published private(set) var habits: [HabitItem] = []
    @Published private var done: [String: Set<UUID>] = [:]

    private let fileURL: URL = {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Habit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data.json")
    }()

    init() {
        guard let data = try? Data(contentsOf: fileURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        habits = snap.habits
        done = snap.done
        // Older data has no colours yet: assign by position.
        if habits.contains(where: { $0.colorIndex == nil }) {
            for i in habits.indices where habits[i].colorIndex == nil {
                habits[i].colorIndex = i % Palette.colors.count
            }
            save()
        }
    }

    // MARK: Habits

    func add(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let used = Set(habits.compactMap(\.colorIndex))
        let color = Palette.colors.indices.first { !used.contains($0) } ?? habits.count % Palette.colors.count
        habits.append(HabitItem(name: trimmed, colorIndex: color))
        save()
    }

    func setColor(_ id: UUID, to index: Int) {
        guard let i = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[i].colorIndex = index
        save()
    }

    /// Moves a habit into the position currently held by `target`.
    func move(_ id: UUID, to target: UUID) {
        guard id != target,
              let from = habits.firstIndex(where: { $0.id == id }),
              let to = habits.firstIndex(where: { $0.id == target }) else { return }
        habits.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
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

    func rename(_ id: UUID, to name: String) {
        guard let i = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[i].name = name
        save()
    }

    func delete(_ id: UUID) {
        habits.removeAll { $0.id == id }
        for key in done.keys { done[key]?.remove(id) }
        save()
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

    /// Completed count among the habits that currently exist.
    func completedCount(on date: Date) -> Int {
        guard let set = done[Self.key(date)] else { return 0 }
        return habits.reduce(0) { $0 + (set.contains($1.id) ? 1 : 0) }
    }

    // MARK: Persistence

    private static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private func save() {
        let snap = Snapshot(habits: habits, done: done)
        guard let data = try? JSONEncoder().encode(snap) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// View-level UI state (kept in an ObservableObject because the SwiftUI
/// property-wrapper macros such as @State need the full Xcode toolchain).
final class UIState: ObservableObject {
    @Published var selected = Calendar.current.startOfDay(for: .now)
    @Published var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @Published var newName = ""
    @Published var hoveredHabit: UUID?
    @Published var pickerHabit: UUID?
    @Published var editing = false
}
