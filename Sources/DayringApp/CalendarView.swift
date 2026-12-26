import SwiftUI
import AppKit
import DayringCore

private enum ResizeEdge {
    case leading
    case trailing
}

private struct CursorHoverModifier: ViewModifier {
    let cursor: NSCursor
    @State private var pushed = false

    func body(content: Content) -> some View {
        content.onHover { hovering in
            if hovering && !pushed {
                cursor.push()
                pushed = true
            } else if !hovering && pushed {
                NSCursor.pop()
                pushed = false
            }
        }
        .onDisappear {
            if pushed {
                NSCursor.pop()
                pushed = false
            }
        }
    }
}

private extension View {
    func cursorOnHover(_ cursor: NSCursor) -> some View {
        modifier(CursorHoverModifier(cursor: cursor))
    }
}

private struct MonthEdgeResizeState {
    let item: TaskItem
    let edge: ResizeEdge
    let originalStart: String
    let originalEnd: String
    var currentStart: String
    var currentEnd: String
    let lease: UUID
}

/// Pure, airy Month Calendar (redundant 周/日 views removed) with single-click cell selection
/// and Quadrant-style floating quick-add / inline edit bubbles (zero forced centered modal dialogs!).
struct CalendarView: View {
    @ObservedObject var state: AppState

    @State private var anchorDate: Date = Date()
    @State private var selectedDateStr: String? = nil
    @State private var quickAddPopoverDate: String? = nil
    @State private var quickAddSpanEnd: String? = nil
    @State private var editingPopoverItemID: UUID? = nil
    @State private var showArrangeDrawer: Bool = false
    @State private var showHeaderCreatePopover: Bool = false

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday first (`一` to `日`)
        return cal
    }

    var body: some View {
        VStack(spacing: 16) {
            headerBar

            HStack(spacing: 16) {
                MonthGridView(
                    state: state,
                    calendar: calendar,
                    anchorDate: anchorDate,
                    selectedDateStr: $selectedDateStr,
                    quickAddPopoverDate: $quickAddPopoverDate,
                    quickAddSpanEnd: $quickAddSpanEnd,
                    editingPopoverItemID: $editingPopoverItemID
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(DateFormatting.monthYearLabel(for: anchorDate, calendar: calendar))
                .transition(.opacity)
                .background(
                    CalendarScrollPagingOverlay { delta in
                        shiftMonth(delta)
                    }
                )

                if showArrangeDrawer {
                    CalendarArrangeDrawer(state: state) { item in
                        editingPopoverItemID = item.id
                    }
                    .frame(width: 244)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(Motion.cardSpring, value: showArrangeDrawer)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }

    private var headerBar: some View {
        let arrangeData = state.unscheduledForArrange
        let pendingCount = arrangeData.undated.count + arrangeData.overdue.count

        return HStack(spacing: 14) {
            Text(DateFormatting.monthYearLabel(for: anchorDate, calendar: calendar))
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .tracking(-0.4)
                .contentTransition(.numericText())

            HStack(spacing: 4) {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)

                Button("今天") {
                    withAnimation(Motion.cardSpring) {
                        anchorDate = Date()
                        selectedDateStr = state.todayString
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Palette.recessed))

                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button {
                withAnimation(Motion.cardSpring) {
                    showArrangeDrawer.toggle()
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(showArrangeDrawer ? Color.white : Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(showArrangeDrawer ? Palette.darkCard : Palette.recessed))
                    if !showArrangeDrawer && pendingCount > 0 {
                        Circle()
                            .fill(Palette.accentWarm)
                            .frame(width: 6, height: 6)
                            .offset(x: 1, y: 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .help("待安排")

            Button {
                showHeaderCreatePopover = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Palette.darkCard))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("n", modifiers: .command)
            .help("新建 (⌘N)")
            .popover(isPresented: $showHeaderCreatePopover, arrowEdge: .bottom) {
                CalendarTaskBubblePopover(
                    state: state,
                    existingItem: nil,
                    initialStartDate: selectedDateStr ?? state.todayString,
                    initialEndDate: nil,
                    onClose: { showHeaderCreatePopover = false }
                )
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: anchorDate) {
            withAnimation(Motion.cardSpring) {
                anchorDate = next
            }
        }
    }
}

// MARK: - Collapsible Right Arrange Drawer

private struct CalendarArrangeDrawer: View {
    @ObservedObject var state: AppState
    let onOpenItem: (TaskItem) -> Void

    var body: some View {
        let data = state.unscheduledForArrange

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("待安排")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(data.undated.count + data.overdue.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.inkMuted)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                if data.undated.isEmpty && data.overdue.isEmpty {
                    Text("已全部排期")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 48)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if !data.overdue.isEmpty {
                            arrangeSection(title: "已过期", items: data.overdue, isOverdue: true)
                        }
                        if !data.undated.isEmpty {
                            arrangeSection(title: "无日期", items: data.undated, isOverdue: false)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .paperSheet(cornerRadius: 22)
    }

    private func arrangeSection(title: String, items: [TaskItem], isOverdue: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOverdue ? Palette.accentWarm : Palette.inkMuted)
                .padding(.horizontal, 6)

            ForEach(items) { item in
                let accent = Palette.eventColor(for: item.colorKey)
                HStack(spacing: 7) {
                    TactileCheckbox(
                        isCompleted: item.isCompleted,
                        accentColor: accent,
                        size: 12.5,
                        style: .roundedSquare,
                        action: { state.toggleCompleted(item) }
                    )
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if isOverdue, let d = item.date {
                        Text(DateFormatting.shortDateLabel(from: d))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.accentWarm)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7.5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.canvas)
                )
                .contentShape(Rectangle())
                .onTapGesture { onOpenItem(item) }
                .draggable(item.id.uuidString)
            }
        }
    }
}

private func monthGridDates(for anchor: Date, calendar: Calendar) -> (month: Int, dates: [Date]) {
    let month = calendar.component(.month, from: anchor)
    let comps = calendar.dateComponents([.year, .month], from: anchor)
    guard let firstOfMonth = calendar.date(from: comps),
          let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
        return (month, [])
    }
    let weekday = calendar.component(.weekday, from: firstOfMonth)
    let leadingOffset = (weekday + 5) % 7
    let totalCells = ((leadingOffset + range.count) <= 35) ? 35 : 42
    let start = calendar.date(byAdding: .day, value: -leadingOffset, to: firstOfMonth) ?? firstOfMonth
    let dates = (0..<totalCells).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    return (month, dates)
}

// MARK: - Month Grid (Mon–Sun, airy layout, single-click bubble, multi-day stretch, +N popover)

private struct MonthGridView: View {
    @ObservedObject var state: AppState
    let calendar: Calendar
    let anchorDate: Date
    @Binding var selectedDateStr: String?
    @Binding var quickAddPopoverDate: String?
    @Binding var quickAddSpanEnd: String?
    @Binding var editingPopoverItemID: UUID?

    private let weekdayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    @State private var selectionStart: String? = nil
    @State private var selectionEnd: String? = nil
    @State private var selectionLease: UUID? = nil
    @State private var edgeResize: MonthEdgeResizeState? = nil

    private var activeSelectionRange: (start: String, end: String)? {
        guard let a = selectionStart, let b = selectionEnd else { return nil }
        return a <= b ? (a, b) : (b, a)
    }

    var body: some View {
        let info = monthGridDates(for: anchorDate, calendar: calendar)
        let rowCount = max(1, info.dates.count / 7)

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdayLabels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }

            Rectangle().fill(Palette.hairline).frame(height: 1)

            GeometryReader { gridGeo in
                let colWidth = gridGeo.size.width / 7.0
                let rowHeight = gridGeo.size.height / CGFloat(rowCount)

                VStack(spacing: 0) {
                    ForEach(0..<rowCount, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { col in
                                let date = info.dates[row * 7 + col]
                                let dateStr = DateFormatting.dateString(from: date, calendar: calendar)
                                let inCurrentMonth = calendar.component(.month, from: date) == info.month
                                let isDragSelected = activeSelectionRange.map { dateStr >= $0.start && dateStr <= $0.end } ?? false

                                MonthDayCell(
                                    state: state,
                                    date: date,
                                    inCurrentMonth: inCurrentMonth,
                                    isCellSelected: (selectedDateStr == dateStr),
                                    isRangeSelected: isDragSelected,
                                    resizeOverride: edgeResize,
                                    cellWidth: colWidth,
                                    quickAddPopoverDate: $quickAddPopoverDate,
                                    quickAddSpanEnd: $quickAddSpanEnd,
                                    editingPopoverItemID: $editingPopoverItemID,
                                    onSingleClickCell: {
                                        withAnimation(Motion.snappy) {
                                            selectedDateStr = dateStr
                                            quickAddSpanEnd = nil
                                            quickAddPopoverDate = dateStr
                                        }
                                    },
                                    onStartEdgeResize: { item, edge in
                                        let origStart = item.date ?? dateStr
                                        let origEnd = item.endDate ?? origStart
                                        let lease = state.beginInteractionLease()
                                        edgeResize = MonthEdgeResizeState(
                                            item: item,
                                            edge: edge,
                                            originalStart: origStart,
                                            originalEnd: origEnd,
                                            currentStart: origStart,
                                            currentEnd: origEnd,
                                            lease: lease
                                        )
                                    },
                                    onUpdateEdgeResize: { deltaDays in
                                        guard var current = edgeResize else { return }
                                        if current.edge == .leading {
                                            let nextStart = DateFormatting.addingDays(deltaDays, to: current.originalStart)
                                            current.currentStart = min(nextStart, current.originalEnd)
                                        } else {
                                            let nextEnd = DateFormatting.addingDays(deltaDays, to: current.originalEnd)
                                            current.currentEnd = max(nextEnd, current.originalStart)
                                        }
                                        edgeResize = current
                                    },
                                    onEndEdgeResize: {
                                        guard let finished = edgeResize else { return }
                                        edgeResize = nil
                                        let endOpt: String? = finished.currentEnd > finished.currentStart ? finished.currentEnd : nil
                                        state.updateItemSpan(finished.item, startDate: finished.currentStart, endDate: endOpt)
                                        state.endInteractionLease(finished.lease)
                                        if finished.currentStart != finished.originalStart || finished.currentEnd != finished.originalEnd {
                                            if let ed = endOpt {
                                                state.showToast("已调整至 \(DateFormatting.shortDateLabel(from: finished.currentStart)) – \(DateFormatting.shortDateLabel(from: ed))")
                                            }
                                        }
                                    }
                                )
                                if col < 6 {
                                    Rectangle().fill(Palette.hairline).frame(width: 1)
                                }
                            }
                        }
                        .frame(height: rowHeight)
                        if row < rowCount - 1 {
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                        }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            guard edgeResize == nil else { return }
                            if selectionLease == nil {
                                selectionLease = state.beginInteractionLease()
                                selectionStart = dateAt(point: value.startLocation, colWidth: colWidth, rowHeight: rowHeight, rowCount: rowCount, dates: info.dates)
                            }
                            selectionEnd = dateAt(point: value.location, colWidth: colWidth, rowHeight: rowHeight, rowCount: rowCount, dates: info.dates)
                        }
                        .onEnded { _ in
                            guard edgeResize == nil else { return }
                            let range = activeSelectionRange
                            let lease = selectionLease
                            selectionStart = nil
                            selectionEnd = nil
                            selectionLease = nil
                            if let lease { state.endInteractionLease(lease) }
                            if let range, range.end > range.start {
                                selectedDateStr = range.start
                                quickAddSpanEnd = range.end
                                quickAddPopoverDate = range.start
                            }
                        }
                )
            }
        }
        .paperSheet(cornerRadius: 22)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func dateAt(point: CGPoint, colWidth: CGFloat, rowHeight: CGFloat, rowCount: Int, dates: [Date]) -> String? {
        let col = max(0, min(6, Int(point.x / max(1, colWidth))))
        let row = max(0, min(rowCount - 1, Int(point.y / max(1, rowHeight))))
        let idx = row * 7 + col
        guard idx >= 0 && idx < dates.count else { return nil }
        return DateFormatting.dateString(from: dates[idx], calendar: calendar)
    }
}

private struct MonthDayCell: View {
    @ObservedObject var state: AppState
    let date: Date
    let inCurrentMonth: Bool
    let isCellSelected: Bool
    let isRangeSelected: Bool
    let resizeOverride: MonthEdgeResizeState?
    let cellWidth: CGFloat
    @Binding var quickAddPopoverDate: String?
    @Binding var quickAddSpanEnd: String?
    @Binding var editingPopoverItemID: UUID?
    let onSingleClickCell: () -> Void
    let onStartEdgeResize: (TaskItem, ResizeEdge) -> Void
    let onUpdateEdgeResize: (Int) -> Void
    let onEndEdgeResize: () -> Void

    @State private var isDropTargeted: Bool = false
    @State private var showMorePopover: Bool = false

    private var dateStr: String { DateFormatting.dateString(from: date) }
    private var isToday: Bool { dateStr == state.todayString }

    private func effectiveSpan(for item: TaskItem) -> (start: String, end: String)? {
        if let ov = resizeOverride, ov.item.id == item.id {
            return (ov.currentStart, ov.currentEnd)
        }
        guard let s = item.date else { return nil }
        return (s, item.endDate ?? s)
    }

    private var dayItems: [TaskItem] {
        state.allItems
            .filter { item in
                guard (!state.hideCompletedItems || !item.isCompleted),
                      let span = effectiveSpan(for: item) else { return false }
                return dateStr >= span.start && dateStr <= span.end
            }
            .sorted { a, b in
                let aMulti = (effectiveSpan(for: a).map { $0.end > $0.start } ?? false)
                let bMulti = (effectiveSpan(for: b).map { $0.end > $0.start } ?? false)
                if aMulti != bMulti { return aMulti && !bMulti }
                if a.hasScheduledTime != b.hasScheduledTime { return a.hasScheduledTime && !b.hasScheduledTime }
                return (a.startMinute ?? 9999) < (b.startMinute ?? 9999)
            }
    }

    var body: some View {
        let items = dayItems
        let dayAnniversaries = state.anniversaries.filter { AnniversaryEngine.occurs($0, on: date) }
        let visibleAnniversaries = Array(dayAnniversaries.prefix(2))
        let maxTaskSlots = max(1, 3 - visibleAnniversaries.count)
        let visible = Array(items.prefix(maxTaskSlots))
        let overflow = max(0, (dayAnniversaries.count - visibleAnniversaries.count) + (items.count - visible.count))
        let subLabel = AnniversaryEngine.calendarDaySubLabel(for: date)
        let isFestival = (subLabel != AnniversaryEngine.shortLunarDayLabel(for: date))

        let cellBgColor: Color = {
            if isDropTargeted { return Palette.accentWarm.opacity(0.09) }
            if isRangeSelected { return Palette.accentWarm.opacity(0.11) }
            if isToday { return Palette.sage.opacity(isCellSelected ? 0.14 : 0.085) }
            if isCellSelected { return Color.black.opacity(0.025) }
            return Color.clear
        }()
        let cellBorderColor: Color = {
            if isDropTargeted { return Palette.accentWarm.opacity(0.55) }
            if isCellSelected { return isToday ? Palette.sage.opacity(0.45) : Palette.darkCard.opacity(0.22) }
            return Color.clear
        }()
        let cellBorderWidth: CGFloat = isDropTargeted ? 1.5 : 1.0
        let quickAddBinding = Binding<Bool>(
            get: { quickAddPopoverDate == dateStr },
            set: { presented in
                if !presented && quickAddPopoverDate == dateStr {
                    quickAddPopoverDate = nil
                    quickAddSpanEnd = nil
                }
            }
        )

        return VStack(alignment: .leading, spacing: 4) {
            // Airy Image-2 inspired header: left day number + right subtle festival / lunar label
            HStack(alignment: .center, spacing: 4) {
                Text(DateFormatting.dayNumber(for: date))
                    .font(.system(size: 12, weight: isToday ? .semibold : .medium, design: .monospaced))
                    .foregroundStyle(isToday ? Color.white : (inCurrentMonth ? Palette.ink : Palette.inkMuted.opacity(0.45)))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(isToday ? Palette.darkCard : Color.clear))

                Spacer(minLength: 2)

                Text(subLabel)
                    .font(.system(size: 10, weight: isFestival ? .medium : .regular))
                    .foregroundStyle(
                        isFestival
                            ? Palette.sage.opacity(inCurrentMonth ? 0.95 : 0.45)
                            : Palette.inkMuted.opacity(inCurrentMonth ? 0.72 : 0.35)
                    )
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 3) {
                ForEach(visibleAnniversaries) { anniv in
                    let accent = Palette.eventColor(for: anniv.colorKey)
                    Button {
                        withAnimation(Motion.sidebarSpring) {
                            state.selectedTab = .anniversary
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 7.5))
                                .foregroundStyle(accent)
                            Text(anniv.title)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(accent.opacity(inCurrentMonth ? 0.92 : 0.50))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(accent.opacity(0.10))
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .help(anniv.title)
                }

                ForEach(visible) { item in
                    monthPill(item: item)
                }

                if overflow > 0 {
                    Button {
                        showMorePopover = true
                    } label: {
                        Text("+\(overflow)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Palette.recessed))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 6)
                    .popover(isPresented: $showMorePopover, arrowEdge: .bottom) {
                        MonthDayMorePopover(
                            state: state,
                            date: date,
                            anniversaries: dayAnniversaries,
                            items: items,
                            onEditItem: { item in
                                showMorePopover = false
                                editingPopoverItemID = item.id
                            }
                        )
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cellBgColor)
        .overlay(
            Rectangle()
                .stroke(cellBorderColor, lineWidth: cellBorderWidth)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSingleClickCell)
        .popover(isPresented: quickAddBinding, arrowEdge: .trailing) {
            CalendarTaskBubblePopover(
                state: state,
                existingItem: nil,
                initialStartDate: dateStr,
                initialEndDate: quickAddSpanEnd,
                onClose: {
                    quickAddPopoverDate = nil
                    quickAddSpanEnd = nil
                }
            )
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let idStr = droppedIDs.first,
                  let item = state.item(byUUIDString: idStr) else { return false }
            state.rescheduleWithDrop(item, toDate: dateStr, startMinute: nil)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }

    @ViewBuilder
    private func monthPill(item: TaskItem) -> some View {
        let accent = Palette.eventColor(for: item.colorKey)
        let span = effectiveSpan(for: item) ?? (dateStr, dateStr)
        let isMulti = span.end > span.start
        let isStart = (span.start == dateStr)
        let isEnd = (span.end == dateStr)
        let leftRadius: CGFloat = isStart ? 5 : 0
        let rightRadius: CGFloat = isEnd ? 5 : 0

        HStack(spacing: 4) {
            if isStart {
                if item.isPointEvent && !isMulti {
                    Circle()
                        .fill(accent)
                        .frame(width: 5.5, height: 5.5)
                } else {
                    // Inline completion checkbox matching Dayring's circular style
                    TactileCheckbox(
                        isCompleted: item.isCompleted,
                        accentColor: accent,
                        borderColor: accent.opacity(0.75),
                        size: 11,
                        style: .circle,
                        hitSize: 18,
                        action: { state.toggleCompleted(item) }
                    )
                }
            }
            if isStart || isMonday(date) {
                Text(item.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                    .strikethrough(item.isCompleted)
                    .lineLimit(1)
            } else {
                Text(" ").font(.system(size: 10.5))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isStart ? 4.5 : 3)
        .padding(.vertical, 2.5)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: leftRadius,
                bottomLeadingRadius: leftRadius,
                bottomTrailingRadius: rightRadius,
                topTrailingRadius: rightRadius,
                style: .continuous
            )
            .fill(item.isPointEvent && !isMulti ? Color.clear : accent.opacity(item.isCompleted ? 0.06 : 0.13))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            editingPopoverItemID = item.id
        }
        .draggable(item.id.uuidString)
        .popover(isPresented: Binding(
            get: { editingPopoverItemID == item.id && isStart },
            set: { if !$0 && editingPopoverItemID == item.id { editingPopoverItemID = nil } }
        ), arrowEdge: .trailing) {
            CalendarTaskBubblePopover(
                state: state,
                existingItem: item,
                initialStartDate: item.date,
                initialEndDate: item.endDate,
                onClose: { editingPopoverItemID = nil }
            )
        }
        .overlay(
            // Left/Right cross-day edge resize strips constrained strictly to pill height
            HStack(spacing: 0) {
                if isStart {
                    Color.clear
                        .frame(width: 5)
                        .contentShape(Rectangle())
                        .cursorOnHover(.resizeLeftRight)
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    if resizeOverride == nil { onStartEdgeResize(item, .leading) }
                                    let delta = Int((value.translation.width / max(40, cellWidth)).rounded())
                                    onUpdateEdgeResize(delta)
                                }
                                .onEnded { _ in onEndEdgeResize() }
                        )
                }
                Spacer(minLength: 0)
                if isEnd {
                    Color.clear
                        .frame(width: 5)
                        .contentShape(Rectangle())
                        .cursorOnHover(.resizeLeftRight)
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    if resizeOverride == nil { onStartEdgeResize(item, .trailing) }
                                    let delta = Int((value.translation.width / max(40, cellWidth)).rounded())
                                    onUpdateEdgeResize(delta)
                                }
                                .onEnded { _ in onEndEdgeResize() }
                        )
                }
            }
        )
        .padding(.leading, isStart ? 6 : 0)
        .padding(.trailing, isEnd ? 6 : 0)
    }

    private func isMonday(_ d: Date) -> Bool {
        Calendar(identifier: .gregorian).component(.weekday, from: d) == 2
    }
}

/// Shared clean floating bubble matching the Quadrant `+` popover (used for both quick-add and inline edit on Month Calendar).
private struct CalendarTaskBubblePopover: View {
    @ObservedObject var state: AppState
    let existingItem: TaskItem?
    let initialStartDate: String?
    let initialEndDate: String?
    let onClose: () -> Void

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var selection = DatePickerSelection()
    @State private var showDatePicker: Bool = false
    @State private var isImportant: Bool = false
    @State private var colorKey: String = "terracotta"
    @State private var ignoreSmartParse: Bool = false
    @State private var titleFocusTrigger: Int = 0
    @FocusState private var notesFocused: Bool

    private var smartResult: SmartDateParseResult {
        SmartDateParser.parse(title, now: state.now)
    }

    var body: some View {
        let accent = Palette.eventColor(for: colorKey)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let item = existingItem {
                    TactileCheckbox(
                        isCompleted: item.isCompleted,
                        accentColor: accent,
                        size: 16,
                        style: .roundedSquare,
                        action: { state.toggleCompleted(item) }
                    )
                } else {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(accent, lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                }

                Rectangle().fill(Palette.hairline).frame(width: 1, height: 14)

                Button {
                    withAnimation(Motion.cardSpring) { showDatePicker.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 12))
                        Text(selection.displayLabel ?? "设置日期")
                            .font(.system(size: 12.5, weight: selection.displayLabel != nil ? .medium : .regular))
                    }
                    .foregroundStyle(selection.displayLabel != nil ? accent : Palette.inkMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(showDatePicker ? Palette.recessed : Color.clear))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    withAnimation(Motion.snappy) { isImportant.toggle() }
                } label: {
                    Image(systemName: isImportant ? "flag.fill" : "flag")
                        .font(.system(size: 13))
                        .foregroundStyle(isImportant ? Palette.accentWarm : Palette.inkMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            VStack(alignment: .leading, spacing: 6) {
                SmartTitleField(
                    text: $title,
                    placeholder: "准备做什么？",
                    fontSize: 17,
                    fontWeight: .semibold,
                    highlightRanges: ignoreSmartParse ? [] : smartResult.highlightRanges,
                    focusTrigger: titleFocusTrigger,
                    onReturn: { notesFocused = true },
                    onCmdReturn: save,
                    onEscape: onClose
                )
                .onChange(of: title) { _, _ in
                    if ignoreSmartParse { ignoreSmartParse = false }
                }

                TextField("添加正文…", text: $notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($notesFocused)
                    .lineLimit(1...4)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.inkSecondary)

                if !ignoreSmartParse && smartResult.hasMatch {
                    SmartParsedGreenBadge(label: smartResult.previewLabel(relativeTo: state.todayString)) {
                        withAnimation(Motion.snappy) { ignoreSmartParse = true }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if showDatePicker {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                DatePickerPopoverView(
                    selection: $selection,
                    accentColor: accent,
                    onClear: {
                        withAnimation(Motion.cardSpring) { showDatePicker = false }
                    },
                    onConfirm: {
                        withAnimation(Motion.cardSpring) { showDatePicker = false }
                    }
                )
                .frame(maxWidth: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            Rectangle().fill(Palette.hairline).frame(height: 1)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    ForEach(Palette.eventColorOptions.prefix(5), id: \.key) { opt in
                        let sel = (colorKey == opt.key)
                        Button {
                            withAnimation(Motion.snappy) { colorKey = opt.key }
                        } label: {
                            Circle()
                                .fill(opt.color)
                                .frame(width: 12, height: 12)
                                .overlay(
                                    Circle()
                                        .stroke(Palette.ink.opacity(0.65), lineWidth: sel ? 1.4 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                if let existingItem {
                    Button("删除") {
                        state.deleteItem(existingItem)
                        onClose()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: 0xC64545))
                    .padding(.trailing, 4)
                }

                Button(existingItem == nil ? "添加" : "保存", action: save)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5.5)
                    .background(Capsule().fill(title.trimmingCharacters(in: .whitespaces).isEmpty ? Palette.inkMuted.opacity(0.4) : Palette.darkCard))
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 302)
        .background(Palette.card)
        .onAppear(perform: loadInitial)
    }

    private func loadInitial() {
        if let item = existingItem {
            title = item.title
            notes = item.notes
            colorKey = item.colorKey
            isImportant = item.isImportant
            var sel = DatePickerSelection(startDate: item.date, endDate: item.endDate, recurrence: item.recurrence)
            if item.hasTimeRange, let s = item.startMinute, let e = item.endMinute {
                sel.timeMode = .range
                sel.startMinute = s
                sel.endMinute = e
            } else if item.isPointEvent, let s = item.startMinute {
                sel.timeMode = .point
                sel.startMinute = s
            }
            selection = sel
        } else {
            selection = DatePickerSelection(startDate: initialStartDate, endDate: initialEndDate)
            titleFocusTrigger += 1
        }
    }

    private func save() {
        let rawTrimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTrimmed.isEmpty else { return }
        let useSmart = !ignoreSmartParse && smartResult.hasMatch
        let finalTitle = (useSmart && !smartResult.cleanedTitle.isEmpty) ? smartResult.cleanedTitle : rawTrimmed
        let resolvedDate = useSmart ? (smartResult.resolvedDate ?? selection.startDate) : selection.startDate
        let startMin: Int? = {
            if useSmart, let s = smartResult.startMinute { return s }
            return (resolvedDate != nil && selection.timeMode != .none) ? selection.startMinute : nil
        }()
        let endMin: Int? = {
            if useSmart, smartResult.startMinute != nil { return smartResult.endMinute }
            return (resolvedDate != nil && selection.timeMode == .range) ? selection.endMinute : nil
        }()
        let resolvedRec = (useSmart ? smartResult.recurrence : nil) ?? selection.recurrence

        if var item = existingItem {
            item.title = finalTitle
            item.notes = notes
            item.date = resolvedDate
            item.endDate = useSmart && smartResult.resolvedDate != nil ? nil : selection.endDate
            item.startMinute = startMin
            item.endMinute = endMin
            item.colorKey = colorKey
            item.isImportant = isImportant
            item.recurrence = resolvedRec
            item.kind = (startMin != nil) ? .event : .task
            state.updateItem(item)
        } else {
            state.addFullItem(
                title: finalTitle,
                notes: notes,
                date: resolvedDate,
                endDate: useSmart && smartResult.resolvedDate != nil ? nil : selection.endDate,
                startMinute: startMin,
                endMinute: endMin,
                colorKey: colorKey,
                isImportant: isImportant,
                isUrgent: false,
                recurrence: resolvedRec
            )
        }
        onClose()
    }
}

private struct MonthDayMorePopover: View {
    @ObservedObject var state: AppState
    let date: Date
    let anniversaries: [AnniversaryItem]
    let items: [TaskItem]
    let onEditItem: (TaskItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(DateFormatting.headerDateLabel(for: date))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Palette.ink)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(anniversaries) { anniv in
                        let accent = Palette.eventColor(for: anniv.colorKey)
                        Button {
                            withAnimation(Motion.sidebarSpring) {
                                state.selectedTab = .anniversary
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(accent)
                                Text(anniv.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(accent)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(accent.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(items) { item in
                        let accent = Palette.eventColor(for: item.colorKey)
                        HStack(spacing: 8) {
                            TactileCheckbox(
                                isCompleted: item.isCompleted,
                                accentColor: accent,
                                size: 14,
                                style: .roundedSquare,
                                action: { state.toggleCompleted(item) }
                            )
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                                .strikethrough(item.isCompleted)
                                .lineLimit(1)
                            Spacer()
                            if let label = item.timeDisplayLabel {
                                Text(label)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Palette.inkMuted)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                        .onTapGesture { onEditItem(item) }
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .frame(width: 248)
        .background(Palette.card)
    }
}

/// Captures mouse scroll-wheel and trackpad two-finger swipes over the Month Calendar grid to flip months cleanly.
private struct CalendarScrollPagingOverlay: NSViewRepresentable {
    let onPageMonth: (Int) -> Void

    func makeNSView(context: Context) -> ScrollMonitorView {
        let view = ScrollMonitorView()
        view.onPageMonth = onPageMonth
        return view
    }

    func updateNSView(_ nsView: ScrollMonitorView, context: Context) {
        nsView.onPageMonth = onPageMonth
    }

    static func dismantleNSView(_ nsView: ScrollMonitorView, coordinator: ()) {
        nsView.tearDown()
    }

    final class ScrollMonitorView: NSView {
        var onPageMonth: ((Int) -> Void)?
        private var monitor: Any?
        private var accumulatedDelta: CGFloat = 0
        private var didTriggerInGesture: Bool = false
        private var lastWheelPageTime: TimeInterval = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    self?.handleScroll(event)
                    return event
                }
            } else if window == nil {
                tearDown()
            }
        }

        func tearDown() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            tearDown()
        }

        private func handleScroll(_ event: NSEvent) {
            guard let hostWindow = self.window, event.window === hostWindow else { return }
            if hostWindow.attachedSheet != nil { return }
            if let keyWin = NSApp.keyWindow, String(describing: type(of: keyWin)).contains("Popover") { return }

            let localPoint = convert(event.locationInWindow, from: nil)
            guard bounds.contains(localPoint) else { return }

            let isTrackpadGesture = (!event.phase.isEmpty || !event.momentumPhase.isEmpty)
            if isTrackpadGesture {
                // Ignore coasting momentum events so one swipe flips strictly one month
                if !event.momentumPhase.isEmpty { return }

                if event.phase.contains(.began) {
                    accumulatedDelta = 0
                    didTriggerInGesture = false
                }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    accumulatedDelta = 0
                    didTriggerInGesture = false
                    return
                }
                if !didTriggerInGesture {
                    let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                        ? event.scrollingDeltaX
                        : event.scrollingDeltaY
                    accumulatedDelta += delta
                    if abs(accumulatedDelta) >= 28 {
                        didTriggerInGesture = true
                        let step = accumulatedDelta < 0 ? 1 : -1
                        onPageMonth?(step)
                    }
                }
            } else {
                // Discrete mouse scroll wheel with brief cooldown
                let now = ProcessInfo.processInfo.systemUptime
                let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                    ? event.scrollingDeltaX
                    : event.scrollingDeltaY
                if abs(delta) >= 2 && (now - lastWheelPageTime) >= 0.26 {
                    lastWheelPageTime = now
                    onPageMonth?(delta < 0 ? 1 : -1)
                }
            }
        }
    }
}
