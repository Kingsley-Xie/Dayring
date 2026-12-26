import SwiftUI
import DayringCore

struct TimetableCreateSlot: Identifiable {
    let id = UUID()
    let date: String
    let startMinute: Int
    let endMinute: Int
}

private enum TimetableHiddenEdge {
    case top
    case bottom
}

private struct TimetablePlacedEvent: Identifiable {
    let id: UUID
    let item: TaskItem
    let isPoint: Bool
    let displayStartMin: Int
    let displayEndMin: Int
    let columnIndex: Int
    let columnCount: Int
}

struct SevenDayTimetableView: View {
    @ObservedObject var state: AppState
    let onCreateSlot: (TimetableCreateSlot) -> Void
    let onEditItem: (TaskItem) -> Void

    private let hourHeight: CGFloat = 52
    private let collapsedBandHeight: CGFloat = 28
    private let gutterWidth: CGFloat = 58

    @State private var earlyExpanded: Bool = false
    @State private var lateExpanded: Bool = false
    @State private var draggingEdge: TimetableHiddenEdge? = nil
    @State private var dragOriginHour: Int? = nil
    @State private var dragPreviewHour: Int? = nil
    @State private var hoveredHandle: TimetableHiddenEdge? = nil
    @State private var hoveredHeaderDate: String? = nil
    @State private var hasAutoScrolled: Bool = false

    private var days: [Date] { state.sevenDayStrip() }

    private var effectiveStartHour: Int {
        if draggingEdge == .top, let preview = dragPreviewHour { return preview }
        return earlyExpanded ? 0 : state.sevenDayVisibleStartHour
    }

    private var effectiveEndHour: Int {
        if draggingEdge == .bottom, let preview = dragPreviewHour { return preview }
        return lateExpanded ? 24 : state.sevenDayVisibleEndHour
    }

    private var visibleStartMin: Int { effectiveStartHour * 60 }
    private var visibleEndMin: Int { effectiveEndHour * 60 }

    private var visibleHourCount: Int { max(1, effectiveEndHour - effectiveStartHour) }
    private var gridHeight: CGFloat { CGFloat(visibleHourCount) * hourHeight }

    private func untimedItems(for dateStr: String) -> [TaskItem] {
        state.allItems
            .filter { $0.spans(date: dateStr) && !$0.hasScheduledTime && (!state.hideCompletedItems || !$0.isCompleted) }
            .sorted { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted && b.isCompleted }
                if a.isImportant != b.isImportant { return a.isImportant && !b.isImportant }
                return a.createdAt < b.createdAt
            }
    }

    private func timedItems(for dateStr: String) -> [TaskItem] {
        state.allItems
            .filter { $0.spans(date: dateStr) && $0.hasScheduledTime && (!state.hideCompletedItems || !$0.isCompleted) }
            .sorted { ($0.startMinute ?? 0) < ($1.startMinute ?? 0) }
    }

    private func hiddenEarlyItems(for dateStr: String, beforeHour hour: Int) -> [TaskItem] {
        let cutoff = hour * 60
        return timedItems(for: dateStr).filter { item in
            guard let s = item.startMinute else { return false }
            return s < cutoff
        }
    }

    private func hiddenLateItems(for dateStr: String, fromHour hour: Int) -> [TaskItem] {
        let cutoff = hour * 60
        return timedItems(for: dateStr).filter { item in
            guard let s = item.startMinute else { return false }
            let e = item.endMinute.map { $0 <= s ? 1440 : $0 } ?? (s + 1)
            return s >= cutoff || e > cutoff
        }
    }

    private var hasAnyUntimed: Bool {
        days.contains { !untimedItems(for: DateFormatting.dateString(from: $0)).isEmpty }
    }

    private var maxUntimedCount: Int {
        days.map { untimedItems(for: DateFormatting.dateString(from: $0)).count }.max() ?? 0
    }

    var body: some View {
        let currentDays = days
        let dateStrings = currentDays.map { DateFormatting.dateString(from: $0) }

        return VStack(spacing: 0) {
            dayHeaderRow(days: currentDays, dateStrings: dateStrings)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            if hasAnyUntimed {
                untimedAllDayRow(dateStrings: dateStrings)
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) {
                        if effectiveStartHour > 0 {
                            collapsedBand(
                                edge: .top,
                                label: "00–\(String(format: "%02d", effectiveStartHour))",
                                dateStrings: dateStrings,
                                itemsProvider: { hiddenEarlyItems(for: $0, beforeHour: effectiveStartHour) },
                                onExpand: {
                                    withAnimation(Motion.snappy) { earlyExpanded = true }
                                }
                            )
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                        } else if earlyExpanded && state.sevenDayVisibleStartHour > 0 {
                            expandedCollapseBar(edge: .top, label: "收起 00–\(String(format: "%02d", state.sevenDayVisibleStartHour))") {
                                withAnimation(Motion.snappy) { earlyExpanded = false }
                            }
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                        }

                        ZStack(alignment: .topLeading) {
                            hourGridContent(dateStrings: dateStrings)

                            // Top hidden-range drag handle on the boundary of effectiveStartHour
                            edgeDragHandle(edge: .top, boundaryHour: effectiveStartHour)
                                .offset(x: 0, y: -11)
                                .zIndex(30)

                            // Bottom hidden-range drag handle on the boundary of effectiveEndHour
                            edgeDragHandle(edge: .bottom, boundaryHour: effectiveEndHour)
                                .offset(x: 0, y: gridHeight - 11)
                                .zIndex(30)
                        }
                        .frame(height: gridHeight)

                        if effectiveEndHour < 24 {
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                            collapsedBand(
                                edge: .bottom,
                                label: "\(String(format: "%02d", effectiveEndHour))–24",
                                dateStrings: dateStrings,
                                itemsProvider: { hiddenLateItems(for: $0, fromHour: effectiveEndHour) },
                                onExpand: {
                                    withAnimation(Motion.snappy) { lateExpanded = true }
                                }
                            )
                        } else if lateExpanded && state.sevenDayVisibleEndHour < 24 {
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                            expandedCollapseBar(edge: .bottom, label: "收起 \(String(format: "%02d", state.sevenDayVisibleEndHour))–24") {
                                withAnimation(Motion.snappy) { lateExpanded = false }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .overlayScrollIndicators()
                }
                .coordinateSpace(name: "timetableScrollCanvas")
                .onAppear {
                    guard !hasAutoScrolled else { return }
                    hasAutoScrolled = true
                    let currentHour = Calendar.current.component(.hour, from: state.now)
                    let target = max(effectiveStartHour, min(effectiveEndHour - 4, max(7, currentHour - 1)))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        withAnimation(.easeOut(duration: 0.28)) {
                            proxy.scrollTo("tt-hour-\(target)", anchor: .top)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paperSheet(cornerRadius: 24)
    }

    // MARK: - Sticky Header Row

    private func dayHeaderRow(days: [Date], dateStrings: [String]) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: gutterWidth, height: 54)

            ForEach(Array(days.enumerated()), id: \.offset) { idx, date in
                let dateStr = dateStrings[idx]
                let isToday = (idx == 0)
                let isHovered = (hoveredHeaderDate == dateStr)
                let comps = Calendar.current.dateComponents([.month, .day], from: date)
                let dayNum = comps.day ?? 1
                let monthNum = comps.month ?? 1
                let weekdayText: String = {
                    if idx == 0 { return "今天" }
                    if idx == 1 { return "明天" }
                    return "周" + DateFormatting.chineseWeekdayShort(for: date)
                }()
                let dateText = (idx == 0 || dayNum == 1) ? "\(monthNum)/\(dayNum)" : "\(dayNum)"

                HStack(spacing: 0) {
                    Rectangle().fill(Palette.hairline.opacity(0.75)).frame(width: 1)

                    ZStack {
                        HStack(spacing: 6) {
                            Text(weekdayText)
                                .font(.system(size: 11.5, weight: isToday ? .semibold : .medium))
                                .foregroundStyle(isToday ? Palette.accentWarm : Palette.inkSecondary)

                            if isToday {
                                Text(dateText)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Capsule().fill(Palette.darkCard))
                            } else {
                                Text(dateText)
                                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Palette.ink)
                            }
                        }

                        if isHovered {
                            HStack {
                                Spacer()
                                Button {
                                    onCreateSlot(TimetableCreateSlot(date: dateStr, startMinute: 540, endMinute: 600))
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .frame(width: 19, height: 19)
                                        .background(Circle().fill(Palette.recessed))
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 8)
                            }
                            .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        withAnimation(Motion.snappy) {
                            if hovering {
                                hoveredHeaderDate = dateStr
                            } else if hoveredHeaderDate == dateStr {
                                hoveredHeaderDate = nil
                            }
                        }
                    }
                }
                .frame(height: 54)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Sticky Untimed ("全天") Row

    private func untimedAllDayRow(dateStrings: [String]) -> some View {
        let computedHeight = min(112, max(36, CGFloat(maxUntimedCount) * 26 + 14))
        return HStack(spacing: 0) {
            Text("全天")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.inkMuted)
                .frame(width: gutterWidth)

            ScrollView(.vertical, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(dateStrings, id: \.self) { dateStr in
                        let items = untimedItems(for: dateStr)
                        HStack(spacing: 0) {
                            Rectangle().fill(Palette.hairline.opacity(0.75)).frame(width: 1)

                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(items) { item in
                                    TimetableUntimedPill(
                                        item: item,
                                        onToggle: { state.toggleCompleted(item) },
                                        onEdit: { onEditItem(item) },
                                        onDelete: { state.deleteItem(item) }
                                    )
                                }
                            }
                            .padding(.horizontal, 5)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            .frame(height: computedHeight)
        }
        .background(Palette.recessed.opacity(0.22))
    }

    // MARK: - Collapsed Early / Late Bands

    private func collapsedBand(
        edge: TimetableHiddenEdge,
        label: String,
        dateStrings: [String],
        itemsProvider: @escaping (String) -> [TaskItem],
        onExpand: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button(action: onExpand) {
                HStack(spacing: 3) {
                    Text(label)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Palette.inkMuted)
                }
                .frame(width: gutterWidth, height: collapsedBandHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点击展开此隐藏时段")

            ForEach(dateStrings, id: \.self) { dateStr in
                let hidden = itemsProvider(dateStr)
                HStack(spacing: 0) {
                    Rectangle().fill(Palette.hairline.opacity(0.65)).frame(width: 1)

                    ZStack {
                        if let first = hidden.first {
                            let accent = Palette.eventColor(for: first.colorKey)
                            Button(action: onExpand) {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(accent)
                                        .frame(width: 4.5, height: 4.5)
                                    Text("\(hidden.count) 项")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule()
                                        .fill(accent.opacity(0.14))
                                        .overlay(Capsule().stroke(accent.opacity(0.26), lineWidth: 0.6))
                                )
                            }
                            .buttonStyle(.plain)
                            .help("点击展开查看隐藏日程")
                        }
                    }
                    .frame(height: collapsedBandHeight)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .background(Palette.recessed.opacity(0.45))
    }

    private func expandedCollapseBar(edge: TimetableHiddenEdge, label: String, onCollapse: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button(action: onCollapse) {
                HStack(spacing: 4) {
                    Image(systemName: edge == .top ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text(label)
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Palette.recessed))
            }
            .buttonStyle(.plain)
            .padding(.leading, 8)
            Spacer()
        }
        .frame(height: 24)
        .background(Palette.recessed.opacity(0.22))
    }

    // MARK: - Draggable Hidden-Range Handles

    private func edgeDragHandle(edge: TimetableHiddenEdge, boundaryHour: Int) -> some View {
        let isActive = (draggingEdge == edge || hoveredHandle == edge)
        let tipText = edge == .top
            ? "拖拽隐藏早间 · \(String(format: "%02d:00", boundaryHour))"
            : "拖拽隐藏晚间 · \(String(format: "%02d:00", boundaryHour))"

        return ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                ZStack {
                    Capsule()
                        .fill(isActive ? Palette.darkCard : Palette.card)
                        .overlay(
                            Capsule().stroke(isActive ? Palette.darkCard : Palette.inkMuted.opacity(0.38), lineWidth: 0.8)
                        )
                        .frame(width: 20, height: 10)
                    VStack(spacing: 2) {
                        Capsule().fill(isActive ? Color.white : Palette.inkMuted.opacity(0.75)).frame(width: 8, height: 1.2)
                        Capsule().fill(isActive ? Color.white : Palette.inkMuted.opacity(0.75)).frame(width: 8, height: 1.2)
                    }
                }
                .frame(width: gutterWidth, height: 22)
                .contentShape(Rectangle())
            }

            if isActive {
                Text(tipText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Palette.darkCard)
                            .shadow(color: .black.opacity(0.14), radius: 6, x: 0, y: 2)
                    )
                    .offset(x: gutterWidth + 6)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering in
            withAnimation(Motion.snappy) {
                if hovering {
                    hoveredHandle = edge
                } else if hoveredHandle == edge {
                    hoveredHandle = nil
                }
            }
            if hovering {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named("timetableScrollCanvas"))
                .onChanged { value in
                    if draggingEdge != edge {
                        draggingEdge = edge
                        dragOriginHour = (edge == .top) ? effectiveStartHour : effectiveEndHour
                    }
                    let origin = dragOriginHour ?? boundaryHour
                    let deltaHours = Int((value.translation.height / hourHeight).rounded())
                    if edge == .top {
                        let maxStart = min(12, effectiveEndHour - 6)
                        dragPreviewHour = max(0, min(maxStart, origin + deltaHours))
                    } else {
                        let minEnd = max(13, effectiveStartHour + 6)
                        dragPreviewHour = max(minEnd, min(24, origin + deltaHours))
                    }
                }
                .onEnded { _ in
                    let finalHour = dragPreviewHour ?? boundaryHour
                    if edge == .top {
                        earlyExpanded = false
                        state.setSevenDayVisibleHours(start: finalHour, end: state.sevenDayVisibleEndHour)
                    } else {
                        lateExpanded = false
                        state.setSevenDayVisibleHours(start: state.sevenDayVisibleStartHour, end: finalHour)
                    }
                    draggingEdge = nil
                    dragOriginHour = nil
                    dragPreviewHour = nil
                }
        )
    }

    // MARK: - Visible Hour Grid & Event Blocks

    private func hourGridContent(dateStrings: [String]) -> some View {
        let nowMin = state.currentFractionalMinute
        let showNowLine = (nowMin >= Double(visibleStartMin) && nowMin <= Double(visibleEndMin))
        let nowY = CGFloat((nowMin - Double(visibleStartMin)) / 60.0) * hourHeight

        return HStack(spacing: 0) {
            // Left hour gutter
            ZStack(alignment: .topTrailing) {
                ForEach(effectiveStartHour..<effectiveEndHour, id: \.self) { hour in
                    let y = CGFloat(hour - effectiveStartHour) * hourHeight
                    Text(String(format: "%02d:00", hour))
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(Palette.inkMuted)
                        .padding(.trailing, 8)
                        .offset(y: max(2, y - 6))
                        .id("tt-hour-\(hour)")
                }
            }
            .frame(width: gutterWidth, height: gridHeight, alignment: .topTrailing)

            // 7 day columns
            GeometryReader { geo in
                let colW = geo.size.width / CGFloat(max(1, dateStrings.count))

                ZStack(alignment: .topLeading) {
                    // Horizontal hour hairlines
                    ForEach(effectiveStartHour...effectiveEndHour, id: \.self) { hour in
                        let y = CGFloat(hour - effectiveStartHour) * hourHeight
                        Rectangle()
                            .fill(Palette.hairline.opacity(hour == effectiveStartHour ? 0.0 : 0.7))
                            .frame(width: geo.size.width, height: 1)
                            .offset(y: y)
                    }

                    // Columns
                    HStack(spacing: 0) {
                        ForEach(Array(dateStrings.enumerated()), id: \.offset) { colIdx, dateStr in
                            let placed = Self.assignTimetableColumns(
                                events: timedItems(for: dateStr),
                                visibleStartMin: visibleStartMin,
                                visibleEndMin: visibleEndMin
                            )

                            ZStack(alignment: .topLeading) {
                                // Clickable empty hour slots
                                VStack(spacing: 0) {
                                    ForEach(effectiveStartHour..<effectiveEndHour, id: \.self) { hour in
                                        Color.clear
                                            .frame(height: hourHeight)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                onCreateSlot(TimetableCreateSlot(
                                                    date: dateStr,
                                                    startMinute: hour * 60,
                                                    endMinute: min(1440, (hour + 1) * 60)
                                                ))
                                            }
                                    }
                                }

                                // Today subtle column wash
                                if colIdx == 0 {
                                    Palette.accentWarm.opacity(0.022)
                                        .allowsHitTesting(false)
                                }

                                // Left vertical hairline divider
                                Rectangle()
                                    .fill(Palette.hairline.opacity(0.75))
                                    .frame(width: 1)
                                    .frame(maxHeight: .infinity, alignment: .leading)

                                // Placed timed events
                                ForEach(placed) { entry in
                                    let innerGap: CGFloat = 3
                                    let sidePad: CGFloat = 4
                                    let usableW = max(16, colW - sidePad * 2 - innerGap * CGFloat(max(0, entry.columnCount - 1)))
                                    let blockW = usableW / CGFloat(max(1, entry.columnCount))
                                    let xOffset = sidePad + CGFloat(entry.columnIndex) * (blockW + innerGap)
                                    let yOffset = CGFloat(entry.displayStartMin - visibleStartMin) / 60.0 * hourHeight
                                    let blockH: CGFloat = {
                                        if entry.isPoint { return 22 }
                                        let raw = CGFloat(entry.displayEndMin - entry.displayStartMin) / 60.0 * hourHeight
                                        return max(26, raw - 1.5)
                                    }()

                                    TimetableEventBlock(
                                        item: entry.item,
                                        isPoint: entry.isPoint,
                                        blockHeight: blockH,
                                        onToggle: { state.toggleCompleted(entry.item) },
                                        onEdit: { onEditItem(entry.item) },
                                        onDelete: { state.deleteItem(entry.item) }
                                    )
                                    .frame(width: blockW, height: blockH)
                                    .offset(x: xOffset, y: yOffset)
                                }

                                // Current-time indicator line on Today column
                                if colIdx == 0 && showNowLine {
                                    HStack(spacing: 0) {
                                        Circle()
                                            .fill(Palette.accentWarm)
                                            .frame(width: 6, height: 6)
                                        Rectangle()
                                            .fill(Palette.accentWarm)
                                            .frame(height: 1.5)
                                    }
                                    .offset(x: -2.5, y: nowY - 3)
                                    .allowsHitTesting(false)
                                }
                            }
                            .frame(width: colW, height: gridHeight, alignment: .topLeading)
                        }
                    }
                }
            }
            .frame(height: gridHeight)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Overlap Column Assignment

    private static func assignTimetableColumns(
        events: [TaskItem],
        visibleStartMin: Int,
        visibleEndMin: Int
    ) -> [TimetablePlacedEvent] {
        struct Working {
            let item: TaskItem
            let isPoint: Bool
            let displayStart: Int
            let displayEnd: Int
            let collisionEnd: Int
            var col: Int = 0
        }

        var working: [Working] = []
        for item in events {
            guard let s = item.startMinute else { continue }
            if let rawEnd = item.endMinute {
                let effectiveEnd = (rawEnd <= s) ? 1440 : rawEnd
                guard effectiveEnd > visibleStartMin && s < visibleEndMin else { continue }
                let clampedStart = max(visibleStartMin, s)
                let clampedEnd = min(visibleEndMin, effectiveEnd)
                let colEnd = max(clampedStart + 30, clampedEnd)
                working.append(Working(item: item, isPoint: false, displayStart: clampedStart, displayEnd: clampedEnd, collisionEnd: colEnd))
            } else {
                guard s >= visibleStartMin && s < visibleEndMin else { continue }
                let colEnd = min(1440, s + 30)
                working.append(Working(item: item, isPoint: true, displayStart: s, displayEnd: s, collisionEnd: colEnd))
            }
        }

        working.sort {
            if $0.displayStart != $1.displayStart { return $0.displayStart < $1.displayStart }
            return $0.collisionEnd > $1.collisionEnd
        }

        // Partition into connected overlap clusters and greedily pack columns
        var result: [TimetablePlacedEvent] = []
        var clusterStart = 0
        while clusterStart < working.count {
            var clusterEnd = clusterStart + 1
            var maxEnd = working[clusterStart].collisionEnd
            while clusterEnd < working.count && working[clusterEnd].displayStart < maxEnd {
                maxEnd = max(maxEnd, working[clusterEnd].collisionEnd)
                clusterEnd += 1
            }

            var columnEnds: [Int] = []
            for idx in clusterStart..<clusterEnd {
                if let reusable = columnEnds.firstIndex(where: { $0 <= working[idx].displayStart }) {
                    working[idx].col = reusable
                    columnEnds[reusable] = working[idx].collisionEnd
                } else {
                    working[idx].col = columnEnds.count
                    columnEnds.append(working[idx].collisionEnd)
                }
            }

            let totalCols = max(1, columnEnds.count)
            for idx in clusterStart..<clusterEnd {
                let w = working[idx]
                result.append(TimetablePlacedEvent(
                    id: w.item.id,
                    item: w.item,
                    isPoint: w.isPoint,
                    displayStartMin: w.displayStart,
                    displayEndMin: w.displayEnd,
                    columnIndex: w.col,
                    columnCount: totalCols
                ))
            }

            clusterStart = clusterEnd
        }
        return result
    }
}

private struct TimetableEventBlock: View {
    let item: TaskItem
    let isPoint: Bool
    let blockHeight: CGFloat
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        let accent = Palette.eventColor(for: item.colorKey)
        let shape = RoundedRectangle(cornerRadius: isPoint ? 7 : 10, style: .continuous)

        Group {
            if isPoint {
                HStack(spacing: 4) {
                    Circle()
                        .fill(accent.opacity(item.isCompleted ? 0.45 : 1.0))
                        .frame(width: 5, height: 5)
                    if let s = item.startMinute {
                        Text(DateFormatting.formatMinute(s))
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(item.isCompleted ? Palette.inkMuted : accent.opacity(0.92))
                    }
                    Text(item.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                        .strikethrough(item.isCompleted, color: Palette.inkMuted.opacity(0.55))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                        .strikethrough(item.isCompleted, color: Palette.inkMuted.opacity(0.55))
                        .lineLimit(blockHeight >= 58 ? 2 : 1)
                    if blockHeight >= 40, let timeLabel = item.timeDisplayLabel {
                        Text(timeLabel)
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(item.isCompleted ? Palette.inkMuted.opacity(0.8) : accent.opacity(0.9))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, blockHeight >= 36 ? 6 : 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(
            shape.fill(accent.opacity(item.isCompleted ? 0.08 : (isPoint ? (isHovered ? 0.28 : 0.22) : (isHovered ? 0.25 : 0.19))))
        )
        .overlay(
            shape.stroke(accent.opacity(item.isCompleted ? 0.16 : (isHovered ? 0.48 : 0.32)), lineWidth: isHovered ? 1.0 : 0.75)
        )
        .contentShape(shape)
        .onTapGesture(perform: onEdit)
        .onHover { h in
            withAnimation(Motion.snappy) { isHovered = h }
        }
        .contextMenu {
            Button("编辑…", action: onEdit)
            Button(item.isCompleted ? "恢复未完成" : "标为完成", action: onToggle)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}

private struct TimetableUntimedPill: View {
    let item: TaskItem
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        let accent = Palette.eventColor(for: item.colorKey)
        HStack(spacing: 4) {
            TactileCheckbox(
                isCompleted: item.isCompleted,
                accentColor: accent,
                borderColor: accent.opacity(0.55),
                size: 12.5,
                style: .circle,
                hitSize: 18,
                action: onToggle
            )
            Text(item.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                .strikethrough(item.isCompleted, color: Palette.inkMuted.opacity(0.55))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? accent.opacity(0.14) : Palette.card.opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(accent.opacity(item.isCompleted ? 0.14 : 0.22), lineWidth: 0.6)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .onHover { h in
            withAnimation(Motion.snappy) { isHovered = h }
        }
        .contextMenu {
            Button("编辑…", action: onEdit)
            Button(item.isCompleted ? "恢复未完成" : "标为完成", action: onToggle)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}
