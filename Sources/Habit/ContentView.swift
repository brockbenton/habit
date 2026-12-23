import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var updater: Updater

    var body: some View {
        Group {
            if ui.showNotes {
                NotesView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        CalendarView()
                        DayDetailView(date: ui.selected)
                    }
                    .padding(24)
                    .padding(.top, 4)
                }
            }
        }
        // The switcher lives in the native title bar; macOS blurs content under it as you scroll.
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 2) {
                    ModeTab(title: "Habits", icon: "checkmark.circle", active: !ui.showNotes) { ui.showNotes = false }
                    ModeTab(title: "Notes", icon: "note.text", active: ui.showNotes) { ui.showNotes = true }
                }
                .padding(2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .animation(.easeOut(duration: 0.15), value: ui.showNotes)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowFrameSaver())
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if updater.state != .idle {
                    UpdateBanner()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if ui.undoID != nil {
                    UndoBanner()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, 16)
        }
        .animation(.easeOut(duration: 0.2), value: ui.undoID)
        .animation(.easeOut(duration: 0.2), value: updater.state)
        .onAppear { KeyShortcuts.install(store: store, ui: ui) }
    }
}

struct ModeTab: View {
    let title: String
    let icon: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .medium))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .background(
                Capsule()
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                    .opacity(active ? 1 : 0)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Remembers the window's size and position between launches.
struct WindowFrameSaver: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { view.window?.setFrameAutosaveName("HabitMainWindow") }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct UpdateBanner: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        HStack(spacing: 12) {
            switch updater.state {
            case .available:
                Text("Update available")
                Button("Install") { updater.update() }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
            case .updating:
                ProgressView().controlSize(.small)
                Text("Updating\u{2026}")
            case .failed:
                Text("Update failed")
                Button("Details") { updater.showFailure() }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
            case .idle:
                EmptyView()
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        )
    }
}

struct UndoBanner: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        HStack(spacing: 12) {
            Text("Archived \u{201C}\(ui.undoName)\u{201D}")
                .lineLimit(1)
            Button("Undo") { ui.undoArchive(store: store) }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(Color.accentColor)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        )
    }
}

/// ← → move a day, ↑ ↓ move a week, 1–9 tick that habit on the selected day.
/// Ignored while a text field is being edited.
enum KeyShortcuts {
    private static var installed = false

    static func install(store: Store, ui: UIState) {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if NSApp.keyWindow?.firstResponder is NSText { return event }
            guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  ui.pickerHabit == nil, !ui.showNotes else { return event }
            switch event.keyCode {
            case 123: ui.shiftDay(by: -1)
            case 124: ui.shiftDay(by: 1)
            case 125: ui.shiftDay(by: 7)
            case 126: ui.shiftDay(by: -7)
            default:
                let dayHabits = store.habits(on: ui.selected)
                guard !ui.editing,
                      let chars = event.charactersIgnoringModifiers, let n = Int(chars),
                      (1...9).contains(n), n <= dayHabits.count else { return event }
                let habit = dayHabits[n - 1]
                store.set(habit.id, done: !store.isDone(habit.id, on: ui.selected), on: ui.selected)
            }
            return nil
        }
    }
}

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

/// Height of one row in the edit list; drag maths relies on it being fixed.
private let rowPitch: CGFloat = 34

struct HabitRow: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let habit: HabitItem
    let index: Int

    private var isDragging: Bool { ui.dragID == habit.id }

    /// Slot the dragged row would land in right now.
    private var dragTarget: Int {
        let moved = Int((ui.dragOffset / rowPitch).rounded())
        return min(max(ui.dragFrom + moved, 0), store.habits.count - 1)
    }

    /// Vertical offset: the dragged row follows the cursor, the rows it
    /// passes over slide out of the way.
    private var yOffset: CGFloat {
        guard ui.dragID != nil else { return 0 }
        if isDragging { return ui.dragOffset }
        let from = ui.dragFrom, to = dragTarget
        if from < to, index > from, index <= to { return -rowPitch }
        if from > to, index >= to, index < from { return rowPitch }
        return 0
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isDragging ? .secondary : .tertiary)
                .frame(width: 20, height: rowPitch)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { value in
                            if ui.dragID != habit.id {
                                ui.dragID = habit.id
                                ui.dragFrom = index
                            }
                            ui.dragOffset = value.translation.height
                        }
                        .onEnded { _ in finishDrag() }
                )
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
            StreakBadge(streak: store.streak(for: habit.id), color: habit.color)
            Button {
                ui.archive(habit, store: store)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Delete habit")
        }
        .padding(.horizontal, isDragging ? 8 : 0)
        .frame(height: rowPitch)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isDragging ? Color(nsColor: .controlBackgroundColor) : .clear)
                .shadow(color: .black.opacity(isDragging ? 0.25 : 0), radius: 8, y: 2)
        )
        .offset(y: yOffset)
        .zIndex(isDragging ? 1 : 0)
        .animation(isDragging ? nil : .easeOut(duration: 0.16), value: yOffset)
    }

    private func finishDrag() {
        let from = ui.dragFrom, to = dragTarget
        // Commit the new order without animation, then keep the row where the
        // cursor left it and ease it into its slot.
        var t = Transaction(animation: nil)
        t.disablesAnimations = true
        withTransaction(t) {
            store.move(from: from, to: to)
            ui.dragOffset -= CGFloat(to - from) * rowPitch
            ui.dragFrom = to
        }
        withAnimation(.easeOut(duration: 0.18)) {
            ui.dragOffset = 0
        }
        // Release the drag state once the settle animation has finished.
        let id = habit.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if ui.dragID == id && ui.dragOffset == 0 { ui.dragID = nil }
        }
    }
}

struct HabitColorPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let habit: HabitItem

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(22), spacing: 8), count: 6)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Palette.order, id: \.self) { index in
                let color = Palette.colors[index]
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
        let habits = store.habits(on: date)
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

    private var dayHabits: [HabitItem] { store.habits(on: date) }
    private var editing: Bool { ui.editing || store.habits.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(editing ? "Habits" : date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                Spacer()
                if !editing && !dayHabits.isEmpty {
                    Text("\(store.completedCount(on: date)) of \(dayHabits.count) done")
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
                VStack(spacing: 0) {
                    ForEach(Array(store.habits.enumerated()), id: \.element.id) { index, habit in
                        HabitRow(habit: habit, index: index)
                    }
                }
                AddHabitField()
                if !store.archived.isEmpty {
                    SectionLabel("Archived")
                        .padding(.top, 14)
                    ForEach(store.archived) { habit in
                        ArchivedRow(habit: habit)
                    }
                }
            } else if dayHabits.isEmpty {
                Text("No habits were being tracked on this day.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(dayHabits) { habit in
                    DayHabitRow(habit: habit, date: date)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ArchivedRow: View {
    @EnvironmentObject private var store: Store
    let habit: HabitItem

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(habit.color.opacity(0.4)).frame(width: 9, height: 9)
                .frame(width: 20)
            Text(habit.name.isEmpty ? "Untitled" : habit.name)
                .foregroundStyle(.secondary)
            Spacer()
            Button { store.restore(habit.id) } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.plain)
            .help("Restore")
            Button { store.deleteForever(habit.id) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .help("Delete forever (removes its history)")
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.vertical, 5)
    }
}

struct DayHabitRow: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    let habit: HabitItem
    let date: Date

    var body: some View {
        let isDone = store.isDone(habit.id, on: date)
        let open = ui.expanded.contains(habit.id)
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                // Only the circle checks the habit off.
                Button {
                    store.set(habit.id, done: !isDone, on: date)
                    if !isDone {
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(isDone ? habit.color : .clear)
                        Circle()
                            .stroke(isDone ? habit.color : habit.color.opacity(0.45), lineWidth: 1.5)
                        if isDone {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .transition(.scale(scale: 0.2).combined(with: .opacity))
                        }
                    }
                    .frame(width: 20, height: 20)
                    .scaleEffect(isDone ? 1 : 0.94)
                    .animation(.spring(response: 0.28, dampingFraction: 0.5), value: isDone)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isDone ? "Mark not done" : "Mark done")

                // The rest of the row opens and closes the notes.
                HStack(spacing: 8) {
                    Text(habit.name.isEmpty ? "Untitled" : habit.name)
                        .strikethrough(isDone, color: .secondary)
                        .foregroundStyle(isDone ? .secondary : .primary)
                    Spacer()
                    StreakBadge(streak: store.streak(for: habit.id), color: habit.color)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .foregroundStyle(habit.notes == nil && !open ? Color.secondary.opacity(0.6) : habit.color)
                        .frame(width: 20)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    // One app-wide animation for both directions, so rows below glide too.
                    withAnimation(.easeInOut(duration: 0.26)) {
                        if open {
                            ui.expanded.remove(habit.id)
                        } else {
                            ui.justOpened = habit.id
                            ui.expanded.insert(habit.id)
                        }
                    }
                }
                .help(open ? "Hide notes" : (habit.notes == nil ? "Add notes" : "Show notes"))
            }
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isDone ? habit.color.opacity(0.12) : Color.primary.opacity(0.04))
            )

            if open {
                PlainTextEditor(
                    text: habit.notes ?? "",
                    inset: 8,
                    fontSize: 12,
                    autoHeight: true,
                    autofocus: ui.justOpened == habit.id
                ) { store.setNotes(habit.id, to: $0) }
                .overlay(alignment: .topLeading) {
                    if (habit.notes ?? "").isEmpty {
                        Text("Add a note\u{2026}")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.04))
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .animation(.easeOut(duration: 0.15), value: isDone)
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
