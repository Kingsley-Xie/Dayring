import SwiftUI
import DayringCore

private enum DateGroupBucket: String, CaseIterable {
    case overdue = "已过期"
    case today = "今天"
    case undated = "无日期"
    case upcoming = "更远"
}

struct QuadrantView: View {
    @ObservedObject var state: AppState
    @Namespace private var dateModeNS
    @State private var showCompleted: Bool = false
    @State private var editingItem: TaskItem? = nil
    @State private var showNewItemSheet: Bool = false

    private var displayMode: QuadrantDateMode { state.quadrantDateMode }

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .center) {
                Text("四象限")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .tracking(-0.4)
                Spacer()

                HStack(spacing: 2) {
                    ForEach(QuadrantDateMode.allCases, id: \.self) { m in
                        let selected = (displayMode == m)
                        Button {
                            withAnimation(Motion.snappy) { state.quadrantDateMode = m }
                        } label: {
                            Text(m.rawValue)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(Color.white)
                                            .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
                                            .matchedGeometryEffect(id: "quadDateModePill", in: dateModeNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(Palette.recessed))

                Button {
                    withAnimation(Motion.snappy) {
                        showCompleted.toggle()
                    }
                } label: {
                    Text(showCompleted ? "隐藏已完成" : "显示已完成")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(showCompleted ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background(Capsule().fill(showCompleted ? Palette.recessedStrong : Palette.recessed))
                }
                .buttonStyle(.plain)

                Button {
                    showNewItemSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
                .help("新建任务 (⌘N)")
                .accessibilityLabel("新建任务")
            }

            // Single unified architectural paper sheet divided by 1pt hairline crosshair axes
            ZStack {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        QuadrantCell(state: state, quadrant: .q1, displayMode: displayMode, showCompleted: showCompleted, onEditItem: { editingItem = $0 })
                        Rectangle()
                            .fill(Palette.hairline)
                            .frame(width: 1)
                        QuadrantCell(state: state, quadrant: .q2, displayMode: displayMode, showCompleted: showCompleted, onEditItem: { editingItem = $0 })
                    }
                    Rectangle()
                        .fill(Palette.hairline)
                        .frame(height: 1)
                    HStack(spacing: 0) {
                        QuadrantCell(state: state, quadrant: .q3, displayMode: displayMode, showCompleted: showCompleted, onEditItem: { editingItem = $0 })
                        Rectangle()
                            .fill(Palette.hairline)
                            .frame(width: 1)
                        QuadrantCell(state: state, quadrant: .q4, displayMode: displayMode, showCompleted: showCompleted, onEditItem: { editingItem = $0 })
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                // Quiet crosshair origin marker
                ZStack {
                    Circle()
                        .fill(Palette.card)
                        .frame(width: 9, height: 9)
                    Circle()
                        .fill(Palette.inkMuted.opacity(0.32))
                        .frame(width: 3.5, height: 3.5)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paperSheet(cornerRadius: 24)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .sheet(item: $editingItem) { item in
            ItemEditorSheet(state: state, existingItem: item)
        }
        .sheet(isPresented: $showNewItemSheet) {
            ItemEditorSheet(state: state)
        }
    }
}

private struct QuadrantCell: View {
    @ObservedObject var state: AppState
    let quadrant: QuadrantKind
    let displayMode: QuadrantDateMode
    let showCompleted: Bool
    let onEditItem: (TaskItem) -> Void

    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var showAddPopover: Bool = false
    @State private var isRenaming: Bool = false
    @State private var renameDraft: String = ""
    @State private var localShowCompleted: Bool = false
    @State private var collapsedGroups: Set<DateGroupBucket> = []

    @FocusState private var renameFocused: Bool

    private var items: [TaskItem] {
        state.allItems
            .filter { QuadrantKind.classify($0) == quadrant }
            .filter { (!state.hideCompletedItems && (showCompleted || localShowCompleted)) || !$0.isCompleted }
            .sorted { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted && b.isCompleted }
                let da = a.date ?? "9999-99-99"
                let db = b.date ?? "9999-99-99"
                if da != db { return da < db }
                return (a.startMinute ?? 9999) < (b.startMinute ?? 9999)
            }
    }

    private func bucket(for item: TaskItem) -> DateGroupBucket {
        guard let d = item.date else { return .undated }
        let today = state.todayString
        if d < today { return .overdue }
        if d == today { return .today }
        return .upcoming
    }

    private var groupedSections: [(bucket: DateGroupBucket, items: [TaskItem])] {
        let current = items
        return DateGroupBucket.allCases.compactMap { b in
            let subset = current.filter { bucket(for: $0) == b }
            return subset.isEmpty ? nil : (b, subset)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(quadrant.accentColor.opacity(isDropTargeted ? 0.18 : 0.0))
                        .frame(width: 16, height: 16)
                    Circle()
                        .fill(quadrant.accentColor)
                        .frame(width: isDropTargeted ? 8.5 : 7, height: isDropTargeted ? 8.5 : 7)
                }
                .frame(width: 12, height: 12)

                if isRenaming {
                    TextField("标题", text: $renameDraft)
                        .textFieldStyle(.plain)
                        .focused($renameFocused)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .onSubmit(commitRename)
                        .onExitCommand { isRenaming = false }
                        .onChange(of: renameFocused) { _, focused in
                            if !focused && isRenaming { commitRename() }
                        }
                } else {
                    Text(state.title(for: quadrant))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .tracking(-0.2)
                        .onTapGesture { beginRename() }
                }

                if !items.isEmpty && !isRenaming {
                    Text("\(items.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.inkMuted.opacity(0.78))
                        .contentTransition(.numericText())
                }

                Spacer()

                if isHovered || showAddPopover {
                    Button {
                        showAddPopover = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Palette.recessed))
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                    .popover(isPresented: $showAddPopover, arrowEdge: .bottom) {
                        QuadrantQuickAddPopover(
                            state: state,
                            quadrant: quadrant,
                            onClose: { showAddPopover = false }
                        )
                    }
                }

                Menu {
                    Button("重命名…", action: beginRename)
                    Button("恢复默认名称") {
                        state.renameQuadrant(quadrant, to: quadrant.defaultTitle)
                    }
                    Divider()
                    Button(localShowCompleted ? "隐藏已完成" : "显示已完成") {
                        withAnimation(Motion.snappy) {
                            localShowCompleted.toggle()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.inkMuted)
                        .frame(width: 22, height: 22)
                        .opacity(isHovered ? 0.9 : 0.28)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 22)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)

            if groupedSections.isEmpty {
                VStack {
                    Spacer()
                    Text(isDropTargeted ? "松手移入此处" : "留白")
                        .font(.system(size: 12, weight: isDropTargeted ? .medium : .regular))
                        .foregroundStyle(isDropTargeted ? quadrant.accentColor.opacity(0.8) : Palette.inkMuted.opacity(0.38))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 18)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(groupedSections, id: \.bucket) { section in
                            let collapsed = collapsedGroups.contains(section.bucket)
                            VStack(alignment: .leading, spacing: 3) {
                                Button {
                                    withAnimation(Motion.snappy) {
                                        if collapsed {
                                            collapsedGroups.remove(section.bucket)
                                        } else {
                                            collapsedGroups.insert(section.bucket)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if collapsed {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 8, weight: .semibold))
                                                .foregroundStyle(Palette.inkMuted.opacity(0.75))
                                        }

                                        Text(section.bucket.rawValue)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .tracking(0.3)
                                            .foregroundStyle(section.bucket == .overdue ? Palette.accentWarm.opacity(0.92) : Palette.inkMuted)

                                        if collapsed {
                                            Text("· \(section.items.count)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(Palette.inkMuted.opacity(0.85))
                                        }

                                        Rectangle()
                                            .fill(Palette.hairline.opacity(collapsed ? 0.5 : 0.85))
                                            .frame(height: 1)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if !collapsed {
                                    VStack(spacing: 1) {
                                        ForEach(section.items) { item in
                                            QuadrantTaskRow(
                                                item: item,
                                                quadrant: quadrant,
                                                displayMode: displayMode,
                                                isOverdue: section.bucket == .overdue,
                                                quadrantTitle: { state.title(for: $0) },
                                                onToggle: { state.toggleCompleted(item) },
                                                onEdit: { onEditItem(item) },
                                                onMove: { targetQ in state.moveItem(item, to: targetQ) },
                                                onSetDate: { dateStr in state.rescheduleItem(item, toDate: dateStr, preserveTime: true) },
                                                onDelete: { state.deleteItem(item) },
                                                todayString: state.todayString
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isDropTargeted ? quadrant.accentColor.opacity(0.055) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isDropTargeted ? quadrant.accentColor.opacity(0.38) : Color.clear, lineWidth: 1.2)
                .padding(6)
        )
        .animation(Motion.snappy, value: isDropTargeted)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(Motion.snappy) { isHovered = hovering }
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let idStr = droppedIDs.first,
                  let item = state.item(byUUIDString: idStr) else { return false }
            state.moveItem(item, to: quadrant)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }

    private func beginRename() {
        renameDraft = state.title(for: quadrant)
        isRenaming = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            renameFocused = true
        }
    }

    private func commitRename() {
        state.renameQuadrant(quadrant, to: renameDraft)
        isRenaming = false
    }
}

/// Floating quick-add popover for a quadrant cell,
/// with smooth in-bubble expansion for the visual date/span picker so macOS popovers never auto-dismiss.
struct QuadrantQuickAddPopover: View {
    @ObservedObject var state: AppState
    let quadrant: QuadrantKind
    let onClose: () -> Void

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var selection = DatePickerSelection()
    @State private var showDatePicker: Bool = false
    @State private var isImportant: Bool = false
    @State private var isUrgent: Bool = false
    @State private var ignoreSmartParse: Bool = false
    @State private var titleFocusTrigger: Int = 0
    @FocusState private var notesFocused: Bool

    private var smartResult: SmartDateParseResult {
        SmartDateParser.parse(title, now: state.now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar: circular ring | divider | 设置日期 | spacer | flag
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(quadrant.accentColor, lineWidth: 1.5)
                    .frame(width: 15.5, height: 15.5)

                Rectangle()
                    .fill(Palette.hairline)
                    .frame(width: 1, height: 14)

                Button {
                    withAnimation(Motion.cardSpring) {
                        showDatePicker.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 12))
                        Text(selection.displayLabel ?? "设置日期")
                            .font(.system(size: 12.5, weight: selection.displayLabel != nil ? .medium : .regular))
                    }
                    .foregroundStyle(selection.displayLabel != nil ? quadrant.accentColor : Palette.inkMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(showDatePicker ? Palette.recessed : Color.clear)
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    withAnimation(Motion.snappy) { isImportant.toggle() }
                } label: {
                    Image(systemName: isImportant ? "flag.fill" : "flag")
                        .font(.system(size: 13))
                        .foregroundStyle(isImportant ? quadrant.accentColor : Palette.inkMuted)
                }
                .buttonStyle(.plain)
                .help("重要")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            // Large "准备做什么？" input with real-time natural-language green highlight
            VStack(alignment: .leading, spacing: 6) {
                SmartTitleField(
                    text: $title,
                    placeholder: "准备做什么？",
                    fontSize: 17,
                    fontWeight: .semibold,
                    highlightRanges: ignoreSmartParse ? [] : smartResult.highlightRanges,
                    focusTrigger: titleFocusTrigger,
                    onReturn: { notesFocused = true },
                    onCmdReturn: submit,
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
            .padding(.vertical, 14)

            if showDatePicker {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                DatePickerPopoverView(
                    selection: $selection,
                    accentColor: quadrant.accentColor,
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

            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(quadrant.accentColor)
                        .frame(width: 6.5, height: 6.5)
                    Text(state.title(for: quadrant))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Button("添加", action: submit)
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
        .onAppear {
            isImportant = quadrant.isImportant
            isUrgent = quadrant.isUrgent
            titleFocusTrigger += 1
        }
    }

    private func submit() {
        let rawTrimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTrimmed.isEmpty else { return }

        let useSmart = !ignoreSmartParse && smartResult.hasMatch
        let finalTitle = (useSmart && !smartResult.cleanedTitle.isEmpty) ? smartResult.cleanedTitle : rawTrimmed
        let resolvedDate = useSmart ? (smartResult.resolvedDate ?? selection.startDate) : selection.startDate

        let colorKey: String = {
            switch quadrant {
            case .q1: return "terracotta"
            case .q2: return "amber"
            case .q3: return "cobalt"
            case .q4: return "emerald"
            }
        }()

        let startMin: Int? = {
            if useSmart, let s = smartResult.startMinute { return s }
            return (resolvedDate != nil && selection.timeMode != .none) ? selection.startMinute : nil
        }()
        let endMin: Int? = {
            if useSmart, smartResult.startMinute != nil { return smartResult.endMinute }
            return (resolvedDate != nil && selection.timeMode == .range) ? selection.endMinute : nil
        }()
        let resolvedRec = (useSmart ? smartResult.recurrence : nil) ?? selection.recurrence

        state.addFullItem(
            title: finalTitle,
            notes: notes,
            date: resolvedDate,
            endDate: useSmart && smartResult.resolvedDate != nil ? nil : selection.endDate,
            startMinute: startMin,
            endMinute: endMin,
            colorKey: colorKey,
            isImportant: isImportant,
            isUrgent: isUrgent,
            recurrence: resolvedRec
        )
        onClose()
    }
}

private struct QuadrantTaskRow: View {
    let item: TaskItem
    let quadrant: QuadrantKind
    let displayMode: QuadrantDateMode
    let isOverdue: Bool
    let quadrantTitle: (QuadrantKind) -> String
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onMove: (QuadrantKind) -> Void
    let onSetDate: (String?) -> Void
    let onDelete: () -> Void
    let todayString: String

    @State private var rowHovered: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            TactileCheckbox(
                isCompleted: item.isCompleted,
                accentColor: quadrant.accentColor,
                borderColor: quadrant.accentColor.opacity(0.55),
                size: 15.5,
                style: .circle,
                action: onToggle
            )

            Text(item.title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(item.isCompleted ? Palette.inkMuted : Palette.ink)
                .strikethrough(item.isCompleted, color: Palette.inkMuted.opacity(0.55))
                .lineLimit(1)

            if item.recurrence != .none {
                Image(systemName: "repeat")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Palette.inkMuted)
            }

            Spacer(minLength: 6)

            if let dateStr = item.date {
                if displayMode == .countdown,
                   let cd = DateFormatting.quadrantDayCountdown(from: todayString, to: dateStr) {
                    Text(cd.text)
                        .font(.system(size: 11, weight: (cd.isOverdue || cd.isToday) ? .medium : .regular, design: .monospaced))
                        .foregroundStyle(
                            (cd.isOverdue || cd.isToday) && !item.isCompleted
                                ? Palette.accentWarm
                                : Palette.inkMuted
                        )
                        .contentTransition(.numericText())
                        .fixedSize()
                } else {
                    Text(DateFormatting.shortDateLabel(from: dateStr))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(isOverdue && !item.isCompleted ? Palette.accentWarm : Palette.inkMuted)
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowHovered ? Palette.recessed.opacity(0.85) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .onHover { hovering in
            withAnimation(Motion.snappy) { rowHovered = hovering }
        }
        .draggable(item.id.uuidString)
        .contextMenu {
            Button("编辑…", action: onEdit)
            Menu("移动到象限") {
                ForEach(QuadrantKind.allCases) { target in
                    Button(quadrantTitle(target)) {
                        onMove(target)
                    }
                }
            }
            Menu("设置日期") {
                Button("今天") { onSetDate(todayString) }
                Button("明天") { onSetDate(DateFormatting.addingDays(1, to: todayString)) }
                Button("清除日期") { onSetDate(nil) }
            }
            Button(item.isCompleted ? "恢复未完成" : "标为完成", action: onToggle)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}
