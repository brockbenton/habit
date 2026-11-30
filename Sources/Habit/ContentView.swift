import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var ui: UIState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                CalendarView()
                DayDetailView(date: ui.selected)
            }
            .padding(24)
            .padding(.top, 4)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Habit list

struct AddHabitField: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 12)
            TextField("Add habit", text: $ui.newName)
                .textFieldStyle(.plain)
                .padding(.leading, 12)
                .onSubmit {
                    store.add(ui.newName)
                    ui.editing = true
                    ui.newName = ""
                }
        }
        .padding(.vertical, 4)
    }
}

struct StreakBadge: View {
    let streak: Int
    let color: Color

    var body: some View {
        if streak > 0 {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill").font(.system(size: 10))
                Text("\(streak)").font(.caption.weight(.medium)).monospacedDigit()
            }
            .foregroundStyle(color)
            .help("\(streak)-day streak")
        }
    }
}

struct HabitRow: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let habit: HabitItem
    private var hovering: Bool { ui.hoveredHabit == habit.id }

    var body: some View {
        let streak = store.streak(for: habit.id)
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 12)
                .opacity(hovering ? 1 : 0)
                .draggable(habit.id.uuidString) {
                    Text(habit.name).padding(6)
                }
                .help("Drag to reorder")
            Button {
                ui.pickerHabit = habit.id
            } label: {
                Circle().fill(habit.color).frame(width: 9, height: 9)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change colour")
            .popover(isPresented: Binding(
                get: { ui.pickerHabit == habit.id },
                set: { if !$0 && ui.pickerHabit == habit.id { ui.pickerHabit = nil } }
            ), arrowEdge: .bottom) {
                HabitColorPicker(habit: habit)
            }
            TextField("Habit", text: Binding(
                get: { habit.name },
                set: { store.rename(habit.id, to: $0) }
            ))
            .textFieldStyle(.plain)
            StreakBadge(streak: streak, color: habit.color)
            Button {
                store.delete(habit.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help("Delete habit")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { ui.hoveredHabit = habit.id } else if ui.hoveredHabit == habit.id { ui.hoveredHabit = nil }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let str = items.first, let dragged = UUID(uuidString: str) else { return false }
            store.move(dragged, to: habit.id)
            return true
        }
    }
}

struct HabitColorPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let habit: HabitItem

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(22), spacing: 8), count: 5)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(Palette.colors.enumerated()), id: \.offset) { index, color in
                Button {
                    store.setColor(habit.id, to: index)
                    ui.pickerHabit = nil
                } label: {
                    Circle().fill(color)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle().stroke(Color.primary.opacity(habit.colorIndex == index ? 0.7 : 0), lineWidth: 2)
                                .padding(-3)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
    }
}

// MARK: - Calendar

struct CalendarView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    private var cal: Calendar { .current }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(ui.month.formatted(.dateTime.month(.wide).year()))
                    .font(.title3.weight(.semibold))
                Spacer()
                HStack(spacing: 14) {
                    navButton("chevron.left") { shift(-1) }
                    Button("Today") {
                        ui.month = cal.dateInterval(of: .month, for: .now)!.start
                        ui.selected = cal.startOfDay(for: .now)
                    }
                    .buttonStyle(.plain)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    navButton("chevron.right") { shift(1) }
                }
            }

            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    Text(s)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 6)
                }
                ForEach(Array(gridDays.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayCell(date: day, isSelected: cal.isDate(day, inSameDayAs: ui.selected))
                            .onTapGesture { ui.selected = day }
                    } else {
                        Color.clear.frame(height: 50)
                    }
                }
            }
        }
    }

    private func navButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }

    private func shift(_ delta: Int) {
        ui.month = cal.date(byAdding: .month, value: delta, to: ui.month)!
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    private var gridDays: [Date?] {
        let range = cal.range(of: .day, in: .month, for: ui.month)!
        let weekday = cal.component(.weekday, from: ui.month)
        let lead = (weekday - cal.firstWeekday + 7) % 7
        let days: [Date?] = range.map { cal.date(byAdding: .day, value: $0 - 1, to: ui.month) }
        return Array(repeating: nil, count: lead) + days
    }
}

struct DayCell: View {
    @EnvironmentObject private var store: Store
    let date: Date
    let isSelected: Bool

    var body: some View {
        let isToday = Calendar.current.isDateInToday(date)
        VStack(spacing: 5) {
            Text("\(Calendar.current.component(.day, from: date))")
                .font(.system(size: 13, weight: isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            DayDots(date: date)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.primary.opacity(0.08) : .clear)
        )
        .contentShape(Rectangle())
    }
}

/// One dot per habit: filled = done, hollow = not done. Dots wrap into rows
/// of 5 (up to 10); beyond that, falls back to a single progress ring.
struct DayDots: View {
    @EnvironmentObject private var store: Store
    let date: Date

    private let perRow = 5

    var body: some View {
        let habits = store.habits
        if habits.count > perRow * 2 {
            ProgressDot(done: store.completedCount(on: date), total: habits.count)
        } else {
            VStack(spacing: 3) {
                ForEach(0..<((habits.count + perRow - 1) / perRow), id: \.self) { row in
                    HStack(spacing: 3) {
                        ForEach(habits[(row * perRow)..<min(habits.count, (row + 1) * perRow)]) { habit in
                            dot(store.isDone(habit.id, on: date), habit.color)
                        }
                    }
                }
            }
        }
    }

    private func dot(_ isDone: Bool, _ color: Color) -> some View {
        Circle()
            .fill(isDone ? color : .clear)
            .overlay(Circle().stroke(isDone ? color : color.opacity(0.35), lineWidth: 1))
            .frame(width: 6, height: 6)
    }
}

/// Empty ring → partial arc → filled dot when everything is done.
struct ProgressDot: View {
    let done: Int
    let total: Int

    var body: some View {
        ZStack {
            if total > 0 {
                if done >= total {
                    Circle().fill(Color.accentColor)
                } else {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1.5)
                    if done > 0 {
                        Circle()
                            .trim(from: 0, to: CGFloat(done) / CGFloat(total))
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
            }
        }
        .frame(width: 8, height: 8)
    }
}

// MARK: - Day detail

struct DayDetailView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let date: Date

    private var editing: Bool { ui.editing || store.habits.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(editing ? "Habits" : date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                Spacer()
                if !editing {
                    Text("\(store.completedCount(on: date)) of \(store.habits.count) done")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !store.habits.isEmpty {
                    Button(ui.editing ? "Done" : "Edit") { ui.editing.toggle() }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.leading, 6)
                }
            }
            if editing {
                ForEach(store.habits) { habit in
                    HabitRow(habit: habit)
                }
                AddHabitField()
            } else {
                ForEach(store.habits) { habit in
                    DayHabitRow(habit: habit, date: date)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DayHabitRow: View {
    @EnvironmentObject private var store: Store
    let habit: HabitItem
    let date: Date

    var body: some View {
        let isDone = store.isDone(habit.id, on: date)
        Button {
            store.set(habit.id, done: !isDone, on: date)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(isDone ? habit.color : .clear)
                    Circle()
                        .stroke(isDone ? habit.color : habit.color.opacity(0.45), lineWidth: 1.5)
                    if isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 20, height: 20)
                Text(habit.name.isEmpty ? "Untitled" : habit.name)
                    .strikethrough(isDone, color: .secondary)
                    .foregroundStyle(isDone ? .secondary : .primary)
                Spacer()
                StreakBadge(streak: store.streak(for: habit.id), color: habit.color)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isDone ? habit.color.opacity(0.12) : Color.primary.opacity(0.04))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: isDone)
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)
    }
}
