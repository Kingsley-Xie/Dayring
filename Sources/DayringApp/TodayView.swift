import SwiftUI
import DayringCore

private struct CornerQuadrantMetrics: Equatable {
    let scale: CGFloat
    let headerFont: CGFloat
    let dotSize: CGFloat
    let titleFont: CGFloat
    let dateFont: CGFloat
    let checkboxSize: CGFloat
    let rowSpacing: CGFloat
    let headerSpacing: CGFloat
    let cornerWidth: CGFloat
    let maxVisibleItems: Int
}

struct TodayView: View {
    @ObservedObject var state: AppState
    @ObservedObject var earthTransition: EarthTransitionState
    @Namespace private var scopeNS
    @Namespace private var clockToggleNS
    @Namespace private var dateStripNS
    @FocusState private var notesFocused: Bool

    init(state: AppState) {
        self.state = state
        self.earthTransition = state.earthTransition
    }

    @State private var showComposer: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftNotes: String = ""
    @State private var draftSelectedQuadrant: QuadrantKind? = nil
    @State private var draftDateSelection = DatePickerSelection()
    @State private var showManualDatePicker: Bool = false
    @State private var ignoreSmartParse: Bool = false
    @State private var titleFocusTrigger: Int = 0

    private var smartDraftResult: SmartDateParseResult {
        SmartDateParser.parse(draftTitle, now: state.now)
    }

    @State private var editingItem: TaskItem? = nil
    @State private var createSlot: TimetableCreateSlot? = nil
    @State private var showQuickNewSheet: Bool = false

    private var isSpace: Bool {
        guard state.selectedTab == .today && state.todayScope == .today else { return false }
        if earthTransition.isTransitioning {
            return earthTransition.isSpaceChromeActive
        }
        return state.earthModeEnabled
    }

    var body: some View {
        Group {
            if state.todayScope == .today {
                todayRingLayout
                    .transition(.opacity.combined(with: .scale(scale: 0.992)))
            } else {
                sevenDayGroupedLayout
                    .transition(.opacity.combined(with: .scale(scale: 0.992)))
            }
        }
        .animation(Motion.cardSpring, value: state.todayScope)
        .sheet(item: $editingItem) { item in
            ItemEditorSheet(state: state, existingItem: item)
        }
        .sheet(item: $createSlot) { slot in
            ItemEditorSheet(
                state: state,
                initialDate: slot.date,
                initialStartMinute: slot.startMinute,
                initialEndMinute: slot.endMinute
            )
        }
        .sheet(isPresented: $showQuickNewSheet) {
            ItemEditorSheet(state: state, initialDate: state.todayString)
        }
    }

    // MARK: - 今日 Mode (24h Ring + Quiet Paper Sheet)

    private var todayRingLayout: some View {
        let panelWidth: CGFloat = 356
        let panelGap: CGFloat = 28
        let panelReservation = panelWidth + panelGap
        let padH: CGFloat = 32
        let padV: CGFloat = 24
        let panelOpen = state.showTodayRightPanel
        let panelSpring = Animation.spring(response: 0.42, dampingFraction: 0.88)

        return GeometryReader { geo in
            let stageW = max(360, geo.size.width - padH * 2)
            let openW = max(360, stageW - panelReservation)
            let ringShiftX: CGFloat = panelOpen ? -(panelReservation / 2.0) : 0

            ZStack(alignment: .trailing) {
                // Layer 1: Constant-width ring/earth stage glides via pure GPU offset (zero reflow/reallocation)
                VStack(spacing: 0) {
                    leftTopBar
                        .padding(.trailing, panelOpen ? panelReservation : 0)

                    ZStack {
                        DayRingChart(state: state, transition: state.earthTransition)
                            .frame(width: openW)
                            .frame(maxHeight: .infinity)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)
                            .offset(x: ringShiftX)

                        if state.showCornerQuadrants && !state.isEditingRoutine {
                            cornerQuadrantsOverlay
                                .padding(.trailing, panelOpen ? panelReservation : 0)
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if state.isEditingRoutine {
                        VStack(spacing: 8) {
                            RoutinePresetBar(state: state, isSpace: isSpace)
                            RoutineInlineControlBar(state: state, isSpace: isSpace)
                        }
                        .frame(maxWidth: openW)
                        .offset(x: ringShiftX)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                }
                .animation(Motion.cardSpring, value: state.isEditingRoutine)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Layer 2: Right schedule card stays mounted and slides smoothly off-screen
                rightPaperSheet
                    .frame(width: panelWidth)
                    .offset(x: panelOpen ? 0 : (panelWidth + padH + 24))
                    .opacity(panelOpen ? 1.0 : 0.0)
                    .allowsHitTesting(panelOpen)
                    .accessibilityHidden(!panelOpen)
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(panelSpring, value: panelOpen)
        }
        .clipped()
        .onChange(of: state.showTodayRightPanel) { _, visible in
            if !visible && showComposer {
                withAnimation(Motion.cardSpring) {
                    showComposer = false
                    showManualDatePicker = false
                }
            }
        }
    }

    private var cornerQuadrantsOverlay: some View {
        GeometryReader { geo in
            let q1 = unfinishedItems(for: .q1)
            let q2 = unfinishedItems(for: .q2)
            let q3 = unfinishedItems(for: .q3)
            let q4 = unfinishedItems(for: .q4)

            let maxRawCount = [q1.count, q2.count, q3.count, q4.count].max() ?? 0
            let maxVisibleCount = max(1, min(5, maxRawCount))
            let hasOverflow = maxRawCount > 5

            let countScale: CGFloat = {
                switch maxVisibleCount {
                case 1: return 1.00
                case 2: return 0.93
                case 3: return 0.86
                case 4: return 0.79
                default: return 0.72
                }
            }()

            let usableH = max(120, geo.size.height - 30)
            let aspectBonus = max(0, min(0.10, (geo.size.width - geo.size.height) / max(1, geo.size.height) * 0.14))
            let verticalBudget = usableH * (0.28 + aspectBonus)
            let baseHeight = 20.0 + 8.0 + CGFloat(maxVisibleCount) * 26.0 + (hasOverflow ? 16.0 : 0.0)
            let clearanceScale = min(1.0, verticalBudget / max(1, baseHeight))

            let cornerWidth = min(296, max(168, geo.size.width * 0.35))
            let widthScale = min(1.0, max(0.76, cornerWidth / 225.0))

            let unifiedScale = max(0.68, min(1.06, min(countScale, min(clearanceScale, widthScale))))
            let metrics = CornerQuadrantMetrics(
                scale: unifiedScale,
                headerFont: 13.5 * unifiedScale,
                dotSize: 7.0 * unifiedScale,
                titleFont: 15.0 * unifiedScale,
                dateFont: 12.5 * unifiedScale,
                checkboxSize: max(11.5, 15.5 * unifiedScale),
                rowSpacing: max(2.0, 7.0 * unifiedScale - 4.0),
                headerSpacing: max(4.0, 8.0 * unifiedScale),
                cornerWidth: cornerWidth,
                maxVisibleItems: 5
            )

            VStack {
                HStack(alignment: .top) {
                    CornerQuadrantCell(
                        state: state,
                        quadrant: .q1,
                        items: q1,
                        metrics: metrics,
                        alignTrailing: false,
                        isSpace: isSpace,
                        onEditItem: { editingItem = $0 }
                    )
                    Spacer()
                    CornerQuadrantCell(
                        state: state,
                        quadrant: .q2,
                        items: q2,
                        metrics: metrics,
                        alignTrailing: true,
                        isSpace: isSpace,
                        onEditItem: { editingItem = $0 }
                    )
                }
                Spacer()
                HStack(alignment: .bottom) {
                    CornerQuadrantCell(
                        state: state,
                        quadrant: .q3,
                        items: q3,
                        metrics: metrics,
                        alignTrailing: false,
                        isSpace: isSpace,
                        onEditItem: { editingItem = $0 }
                    )
                    Spacer()
                    CornerQuadrantCell(
                        state: state,
                        quadrant: .q4,
                        items: q4,
                        metrics: metrics,
                        alignTrailing: true,
                        isSpace: isSpace,
                        onEditItem: { editingItem = $0 }
                    )
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 8)
            .padding(.horizontal, 4)
            .animation(Motion.cardSpring, value: metrics)
        }
    }

    private func unfinishedItems(for quadrant: QuadrantKind) -> [TaskItem] {
        state.allItems
            .filter { QuadrantKind.classify($0) == quadrant && !$0.isCompleted }
            .sorted { ($0.date ?? "9999-99-99") < ($1.date ?? "9999-99-99") }
    }

    // MARK: - 七日 Mode (Merged into 今日 via segmented toggle)

    private var sevenDayGroupedLayout: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center) {
                HStack(spacing: 14) {
                    Text("未来七日")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .tracking(-0.4)
                    scopeSegmentedPill
                }

                Spacer()

                if state.sevenDayVisibleStartHour != 5 || state.sevenDayVisibleEndHour != 24 {
                    Button {
                        state.setSevenDayVisibleHours(start: 5, end: 24)
                    } label: {
                        Text("重置时段")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(Capsule().fill(Palette.recessed))
                    }
                    .buttonStyle(.plain)
                    .help("恢复默认显示时段 05:00–24:00")
                }

                clockModeSegmentedPill

                Button {
                    showQuickNewSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
                .help("新建日程 (⌘N)")
                .accessibilityLabel("新建日程")
            }

            SevenDayTimetableView(
                state: state,
                onCreateSlot: { createSlot = $0 },
                onEditItem: { editingItem = $0 }
            )
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }

    // MARK: - Shared Controls

    private var scopeSegmentedPill: some View {
        HStack(spacing: 2) {
            ForEach(TodayScope.allCases, id: \.self) { s in
                let selected = (state.todayScope == s)
                Button {
                    withAnimation(Motion.snappy) { state.todayScope = s }
                } label: {
                    Text(s.rawValue)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(
                            selected
                                ? (isSpace ? Color.white : Palette.ink)
                                : (isSpace ? Color.white.opacity(0.62) : Palette.inkSecondary)
                        )
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(isSpace ? Color.white.opacity(0.22) : Color.white)
                                    .shadow(color: isSpace ? .clear : .black.opacity(0.05), radius: 2, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "todayScopePill", in: scopeNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(isSpace ? Color.white.opacity(0.11) : Palette.recessed))
    }

    private var clockModeSegmentedPill: some View {
        HStack(spacing: 2) {
            ForEach(ClockDisplayMode.allCases, id: \.self) { mode in
                let isSelected = (state.clockMode == mode)
                Button {
                    withAnimation(Motion.snappy) {
                        state.clockMode = mode
                    }
                } label: {
                    Text(mode.rawValue)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(
                            isSelected
                                ? (isSpace ? Color.white : Palette.ink)
                                : (isSpace ? Color.white.opacity(0.62) : Palette.inkSecondary)
                        )
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(isSpace ? Color.white.opacity(0.22) : Color.white)
                                    .shadow(color: isSpace ? .clear : .black.opacity(0.05), radius: 2, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "clockModePill", in: clockToggleNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(isSpace ? Color.white.opacity(0.11) : Palette.recessed))
    }

    // MARK: - Left Exhibition Stage

    private var leftTopBar: some View {
        let displayDate = DateFormatting.date(from: state.selectedDate) ?? state.now
        return HStack(alignment: .center) {
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(DateFormatting.headerDateLabel(for: displayDate))
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.95) : Palette.ink)
                        .tracking(-0.4)
                    Text(shortWeekdayLabel(for: displayDate))
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.66) : Palette.inkSecondary)
                }
                scopeSegmentedPill
            }

            Spacer()

            HStack(spacing: 8) {
                if !state.isEditingRoutine {
                    clockModeSegmentedPill

                    Button {
                        state.setEarthModeEnabled(!state.earthModeEnabled)
                    } label: {
                        Image(systemName: "globe.asia.australia")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(state.earthModeEnabled ? Color.white : Palette.inkSecondary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(isSpace ? Color.white.opacity(0.22) : (state.earthModeEnabled ? Palette.darkCard : Palette.recessed)))
                            .overlay(
                                Circle()
                                    .stroke(isSpace ? Color.white.opacity(0.28) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("地球昼夜模式 (E)")
                    .accessibilityLabel("地球昼夜模式")
                }

                Button {
                    withAnimation(Motion.cardSpring) {
                        state.isEditingRoutine.toggle()
                        if state.isEditingRoutine {
                            if state.selectedRoutineID == nil {
                                state.selectedRoutineID = state.routineBlocks.first?.id
                            }
                            state.hoveredRingTarget = nil
                        } else {
                            state.saveRoutines(state.routineBlocks)
                        }
                    }
                } label: {
                    if state.isEditingRoutine {
                        Text("完成")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSpace ? Palette.ink : Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(isSpace ? Color.white : Palette.darkCard))
                    } else {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isSpace ? Color.white.opacity(0.78) : Palette.inkSecondary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(isSpace ? Color.white.opacity(0.11) : Palette.recessed))
                    }
                }
                .buttonStyle(.plain)
                .help("在圆环上编辑作息")
                .accessibilityLabel("作息环")

                Button {
                    state.toggleTodayRightPanel()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(
                            state.showTodayRightPanel
                                ? (isSpace ? Color.white : Palette.ink)
                                : (isSpace ? Color.white.opacity(0.66) : Palette.inkSecondary)
                        )
                        .frame(width: 30, height: 30)
                        .background(
                            Circle().fill(
                                isSpace
                                    ? Color.white.opacity(state.showTodayRightPanel ? 0.20 : 0.10)
                                    : (state.showTodayRightPanel ? Palette.recessedStrong : Palette.recessed)
                            )
                        )
                }
                .buttonStyle(.plain)
                .help(state.showTodayRightPanel ? "收起右侧日程卡片 (Tab)" : "展开右侧日程卡片 (Tab)")
                .accessibilityLabel(state.showTodayRightPanel ? "收起右侧日程卡片" : "展开右侧日程卡片")
            }
        }
        .animation(.easeInOut(duration: 0.32), value: isSpace)
    }

    // MARK: - Right Quiet Paper Sheet

    private var rightPaperSheet: some View {
        VStack(spacing: 0) {
            sevenDayStrip
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 12)

            Rectangle()
                .fill(isSpace ? Color.white.opacity(0.09) : Palette.hairline)
                .frame(height: 1)

            // Header with inline progress bar moved next to `日程`
            HStack(spacing: 12) {
                Text("日程")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSpace ? Color.white.opacity(0.92) : Palette.ink)

                HStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(isSpace ? Color.white.opacity(0.13) : Palette.recessedStrong)
                            .frame(width: 68, height: 3.5)
                        Capsule()
                            .fill(isSpace ? Color.white.opacity(0.84) : Palette.ink.opacity(0.78))
                            .frame(width: max(0, 68 * state.completionRatio), height: 3.5)
                            .animation(Motion.cardSpring, value: state.completionRatio)
                    }
                    Text("\(state.completedCount) / \(state.totalCount)")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.58) : Palette.inkSecondary)
                        .contentTransition(.numericText())
                }

                Spacer()
                Button {
                    toggleComposer()
                } label: {
                    Image(systemName: showComposer ? "xmark" : "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            isSpace
                                ? Color.white.opacity(showComposer ? 0.94 : 0.76)
                                : (showComposer ? Palette.ink : Palette.inkSecondary)
                        )
                        .frame(width: 28, height: 28)
                        .background(
                            Circle().fill(
                                isSpace
                                    ? Color.white.opacity(showComposer ? 0.22 : 0.11)
                                    : (showComposer ? Palette.recessedStrong : Palette.recessed)
                            )
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
                .help("添加 (⌘N)")
                .accessibilityLabel("添加")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 10)

            if showComposer {
                inlineComposer
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            listContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .adaptiveSheet(isSpace: isSpace, cornerRadius: 22)
        .animation(.easeInOut(duration: 0.34), value: isSpace)
    }

    private var sevenDayStrip: some View {
        let days = state.weekStrip() // Unified Monday–Sunday order (`一` to `日`)
        let todayWarm = isSpace ? Color(hex: 0xFF8C61) : Palette.accentWarm
        return HStack(spacing: 2) {
            ForEach(days, id: \.self) { date in
                let dateStr = DateFormatting.dateString(from: date)
                let isSelected = (state.selectedDate == dateStr)
                let isToday = (dateStr == state.todayString)
                let hasItems = state.allItems.contains { $0.spans(date: dateStr) && !$0.isCompleted }

                Button {
                    state.selectDate(dateStr)
                } label: {
                    VStack(spacing: 5) {
                        Text(DateFormatting.chineseWeekdayShort(for: date))
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.78) : (isToday ? todayWarm : (isSpace ? Color.white.opacity(0.46) : Palette.inkMuted)))
                        Text(DateFormatting.dayNumber(for: date))
                            .font(.system(size: 14, weight: isSelected ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(isSelected ? Color.white : (isToday ? todayWarm : (isSpace ? Color.white.opacity(0.88) : Palette.ink)))
                        Circle()
                            .fill(hasItems ? (isSelected ? todayWarm : (isSpace ? Color.white.opacity(0.42) : Palette.inkMuted.opacity(0.55))) : .clear)
                            .frame(width: 3.5, height: 3.5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if isSelected {
                            if isSpace {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(0.18))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(Color.white.opacity(0.24), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "dateStripPill", in: dateStripNS)
                            } else {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Palette.darkCard)
                                    .matchedGeometryEffect(id: "dateStripPill", in: dateStripNS)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var inlineComposer: some View {
        let parsed = smartDraftResult
        let useSmart = !ignoreSmartParse && parsed.hasMatch
        let accent: Color = draftSelectedQuadrant?.accentColor ?? (isSpace ? Color.white.opacity(0.88) : Palette.ink)
        let hasManualDate = draftDateSelection.startDate != nil
        let isEmptyTitle = draftTitle.trimmingCharacters(in: .whitespaces).isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    SmartTitleField(
                        text: $draftTitle,
                        placeholder: "准备做什么？",
                        fontSize: 18,
                        fontWeight: .semibold,
                        highlightRanges: ignoreSmartParse ? [] : parsed.highlightRanges,
                        focusTrigger: titleFocusTrigger,
                        isDarkSurface: isSpace,
                        onReturn: { notesFocused = true },
                        onCmdReturn: submitQuickAdd,
                        onEscape: {
                            withAnimation(Motion.cardSpring) {
                                showComposer = false
                                showManualDatePicker = false
                            }
                        }
                    )
                    .onChange(of: draftTitle) { _, _ in
                        if ignoreSmartParse { ignoreSmartParse = false }
                    }

                    TextField("添加正文…", text: $draftNotes, axis: .vertical)
                        .textFieldStyle(.plain)
                        .focused($notesFocused)
                        .lineLimit(1...4)
                        .font(.system(size: 13))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.76) : Palette.inkSecondary)
                        .environment(\.colorScheme, isSpace ? .dark : .light)
                        .onExitCommand {
                            withAnimation(Motion.cardSpring) {
                                showComposer = false
                                showManualDatePicker = false
                            }
                        }

                    if useSmart {
                        SmartParsedGreenBadge(label: parsed.previewLabel(relativeTo: state.todayString), isDarkSurface: isSpace) {
                            withAnimation(Motion.snappy) { ignoreSmartParse = true }
                        }
                    } else if hasManualDate, let label = draftDateSelection.displayLabel {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(label)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                            Button {
                                withAnimation(Motion.snappy) { draftDateSelection = DatePickerSelection() }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(isSpace ? Color.white.opacity(0.55) : Palette.inkMuted)
                            }
                            .buttonStyle(.plain)
                        }
                        .foregroundStyle(accent.opacity(isSpace ? 0.94 : 0.88))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(accent.opacity(isSpace ? 0.16 : 0.10)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Vertical 4-quadrant hover-zoom color rail (optional — click again to deselect)
                VStack(spacing: 8) {
                    ForEach(QuadrantKind.allCases) { q in
                        HoverZoomQuadrantDot(
                            quadrant: q,
                            label: state.title(for: q),
                            isSelected: draftSelectedQuadrant == q,
                            action: {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.72)) {
                                    draftSelectedQuadrant = (draftSelectedQuadrant == q) ? nil : q
                                }
                            }
                        )
                    }
                }
                .padding(.top, 2)
            }

            Rectangle().fill(isSpace ? Color.white.opacity(0.10) : Palette.hairline).frame(height: 1)

            HStack(spacing: 8) {
                Button {
                    withAnimation(Motion.cardSpring) { showManualDatePicker.toggle() }
                } label: {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 12.5))
                        .foregroundStyle((hasManualDate || showManualDatePicker) ? accent : (isSpace ? Color.white.opacity(0.68) : Palette.inkMuted))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(showManualDatePicker ? (isSpace ? Color.white.opacity(0.14) : Palette.recessed) : Color.clear))
                }
                .buttonStyle(.plain)
                .help("手动设置日期/时间")
                .popover(isPresented: $showManualDatePicker, arrowEdge: .bottom) {
                    DatePickerPopoverView(
                        selection: $draftDateSelection,
                        accentColor: draftSelectedQuadrant?.accentColor ?? Palette.accentWarm,
                        onClear: {
                            withAnimation(Motion.cardSpring) { showManualDatePicker = false }
                        },
                        onConfirm: {
                            withAnimation(Motion.cardSpring) { showManualDatePicker = false }
                        }
                    )
                    .frame(width: 296)
                    .background(Palette.card)
                }

                if let q = draftSelectedQuadrant {
                    Text(state.title(for: q))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(q.accentColor)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Spacer()

                Button("保存", action: submitQuickAdd)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(
                        (isSpace && !isEmptyTitle && draftSelectedQuadrant == nil)
                            ? Palette.ink
                            : (isSpace && isEmptyTitle ? Color.white.opacity(0.55) : Color.white)
                    )
                    .padding(.horizontal, 13)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule().fill(
                            isEmptyTitle
                                ? (isSpace ? Color.white.opacity(0.18) : Palette.inkMuted.opacity(0.42))
                                : (draftSelectedQuadrant?.accentColor ?? (isSpace ? Color.white.opacity(0.92) : Palette.darkCard))
                        )
                    )
                    .disabled(isEmptyTitle)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isSpace ? Color.white.opacity(0.08) : Palette.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(
                            draftSelectedQuadrant.map { $0.accentColor.opacity(isSpace ? 0.52 : 0.28) } ?? (isSpace ? Color.white.opacity(0.14) : Palette.hairline),
                            lineWidth: 1
                        )
                )
                .shadow(color: Color.black.opacity(isSpace ? 0.26 : 0.055), radius: 14, x: 0, y: 6)
        )
        .animation(Motion.snappy, value: draftSelectedQuadrant)
    }

    private var listContent: some View {
        let events = state.scheduledItemsForSelectedDay
        let tasks = state.untimedTasksForSelectedDay

        return ScrollView(.vertical, showsIndicators: false) {
            if events.isEmpty && tasks.isEmpty {
                VStack {
                    Spacer().frame(height: 80)
                    Text("今日留白")
                        .font(.system(size: 13))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.38) : Palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(events) { item in
                        QuietItemRow(
                            item: item,
                            rightLabel: rightTimeLabel(for: item),
                            isCountdownActive: state.clockMode == .countdown && !item.isCompleted,
                            isHighlighted: isRowHighlighted(item),
                            isSpace: isSpace,
                            onToggle: { state.toggleCompleted(item) },
                            onEdit: { editingItem = item },
                            onToggleImportant: { state.toggleImportant(item) },
                            onDelete: { state.deleteItem(item) },
                            onHover: { hovering in
                                withAnimation(Motion.ringHover) {
                                    if hovering {
                                        state.hoveredTaskID = item.id
                                    } else if state.hoveredTaskID == item.id {
                                        state.hoveredTaskID = nil
                                    }
                                }
                            }
                        )
                    }

                    if !events.isEmpty && !tasks.isEmpty {
                        Rectangle()
                            .fill(isSpace ? Color.white.opacity(0.09) : Palette.hairline)
                            .frame(height: 1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                    }

                    ForEach(tasks) { item in
                        QuietItemRow(
                            item: item,
                            rightLabel: nil,
                            isCountdownActive: false,
                            isHighlighted: false,
                            isSpace: isSpace,
                            onToggle: { state.toggleCompleted(item) },
                            onEdit: { editingItem = item },
                            onToggleImportant: { state.toggleImportant(item) },
                            onDelete: { state.deleteItem(item) },
                            onHover: { _ in }
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rightTimeLabel(for item: TaskItem) -> String? {
        if state.clockMode == .countdown {
            if item.isCompleted {
                return item.timeDisplayLabel
            }
            return state.calmCountdownLabel(for: item)
        }
        return item.timeDisplayLabel
    }

    private func shortWeekdayLabel(for date: Date) -> String {
        "周" + DateFormatting.chineseWeekdayShort(for: date)
    }

    private func isRowHighlighted(_ item: TaskItem) -> Bool {
        if state.hoveredTaskID == item.id { return true }
        if case .event(let hovered, _) = state.hoveredRingTarget, hovered.id == item.id {
            return true
        }
        if case .event(let inspected, _) = state.effectiveInspectedTarget, inspected.id == item.id {
            return true
        }
        return false
    }

    private func toggleComposer() {
        if !state.showTodayRightPanel {
            state.setTodayRightPanelVisible(true)
            withAnimation(Motion.cardSpring) {
                showComposer = true
                showManualDatePicker = false
                ignoreSmartParse = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                titleFocusTrigger += 1
            }
            return
        }
        withAnimation(Motion.cardSpring) {
            showComposer.toggle()
            showManualDatePicker = false
            ignoreSmartParse = false
        }
        if showComposer {
            titleFocusTrigger += 1
        }
    }

    private func submitQuickAdd() {
        let rawTrimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTrimmed.isEmpty else { return }

        let parsed = smartDraftResult
        let useSmart = !ignoreSmartParse && parsed.hasMatch
        let finalTitle = (useSmart && !parsed.cleanedTitle.isEmpty) ? parsed.cleanedTitle : rawTrimmed

        let resolvedDate = (useSmart ? parsed.resolvedDate : nil) ?? draftDateSelection.startDate ?? state.selectedDate
        let resolvedEndDate = (useSmart && parsed.resolvedDate != nil) ? nil : draftDateSelection.endDate
        let startMin: Int? = {
            if useSmart, let s = parsed.startMinute { return s }
            return (draftDateSelection.startDate != nil && draftDateSelection.timeMode != .none) ? draftDateSelection.startMinute : nil
        }()
        let endMin: Int? = {
            if useSmart, parsed.startMinute != nil { return parsed.endMinute }
            return (draftDateSelection.startDate != nil && draftDateSelection.timeMode == .range) ? draftDateSelection.endMinute : nil
        }()
        let resolvedRec = (useSmart ? parsed.recurrence : nil) ?? draftDateSelection.recurrence

        let (isImp, isUrg, colorKey): (Bool, Bool, String) = {
            switch draftSelectedQuadrant {
            case .q1: return (true, true, "terracotta")
            case .q2: return (true, false, "amber")
            case .q3: return (false, true, "cobalt")
            case .q4: return (false, false, "emerald")
            case nil: return (false, false, startMin != nil ? "cobalt" : "emerald")
            }
        }()

        state.addFullItem(
            title: finalTitle,
            notes: draftNotes,
            date: resolvedDate,
            endDate: resolvedEndDate,
            startMinute: startMin,
            endMinute: endMin,
            colorKey: colorKey,
            isImportant: isImp,
            isUrgent: isUrg,
            recurrence: resolvedRec
        )

        draftTitle = ""
        draftNotes = ""
        draftSelectedQuadrant = nil
        draftDateSelection = DatePickerSelection()
        showManualDatePicker = false
        ignoreSmartParse = false
        withAnimation(Motion.cardSpring) {
            showComposer = false
        }
    }
}

private struct HoverZoomQuadrantDot: View {
    let quadrant: QuadrantKind
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(quadrant.accentColor)
                .frame(width: 11, height: 11)
                .overlay(
                    Circle()
                        .stroke(quadrant.accentColor.opacity(0.65), lineWidth: isSelected ? 1.5 : 0)
                        .padding(-3)
                )
                .scaleEffect(isHovered ? 1.38 : (isSelected ? 1.15 : 1.0))
                .animation(.spring(response: 0.20, dampingFraction: 0.68), value: isHovered)
                .animation(.spring(response: 0.20, dampingFraction: 0.72), value: isSelected)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .onHover { h in isHovered = h }
    }
}

private struct CornerQuadrantCell: View {
    @ObservedObject var state: AppState
    let quadrant: QuadrantKind
    let items: [TaskItem]
    let metrics: CornerQuadrantMetrics
    let alignTrailing: Bool
    let isSpace: Bool
    let onEditItem: (TaskItem) -> Void

    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var showAddPopover: Bool = false
    @State private var isRenaming: Bool = false
    @State private var renameDraft: String = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        let cbHitSize = max(metrics.checkboxSize + 10, 24)
        let overflowPadding = max(18, cbHitSize + 2)
        let titleInk: Color = isSpace ? Color.white.opacity(0.92) : Palette.ink
        let mutedInk: Color = isSpace ? Color.white.opacity(0.56) : Palette.inkMuted
        let urgentInk: Color = isSpace ? Color(hex: 0xFF9366) : Palette.accentWarm

        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: metrics.headerSpacing) {
            HStack(spacing: 6) {
                if !alignTrailing {
                    Circle()
                        .fill(quadrant.accentColor)
                        .frame(width: metrics.dotSize, height: metrics.dotSize)
                    headerTitle(titleInk: titleInk)
                    addButton
                } else {
                    addButton
                    headerTitle(titleInk: titleInk)
                    Circle()
                        .fill(quadrant.accentColor)
                        .frame(width: metrics.dotSize, height: metrics.dotSize)
                }
            }
            .contextMenu {
                Button("重命名…", action: beginRename)
                Button("恢复默认名称") {
                    state.renameQuadrant(quadrant, to: quadrant.defaultTitle)
                }
            }

            if items.isEmpty {
                Text(isDropTargeted ? "松手移入" : "—")
                    .font(.system(size: isDropTargeted ? max(11.5, metrics.headerFont * 0.9) : metrics.headerFont, weight: isDropTargeted ? .medium : .regular))
                    .foregroundStyle(isDropTargeted ? quadrant.accentColor : mutedInk)
                    .frame(minHeight: 28, alignment: alignTrailing ? .trailing : .leading)
            } else {
                VStack(alignment: alignTrailing ? .trailing : .leading, spacing: metrics.rowSpacing) {
                    ForEach(items.prefix(metrics.maxVisibleItems)) { item in
                        cornerTaskRow(
                            item: item,
                            titleInk: titleInk,
                            mutedInk: mutedInk,
                            urgentInk: urgentInk,
                            cbHitSize: cbHitSize
                        )
                    }
                    if items.count > metrics.maxVisibleItems {
                        Text("+\(items.count - metrics.maxVisibleItems)")
                            .font(.system(size: max(10, metrics.dateFont - 0.5), design: .monospaced))
                            .foregroundStyle(mutedInk)
                            .padding(.leading, alignTrailing ? 0 : overflowPadding)
                            .padding(.trailing, alignTrailing ? overflowPadding : 0)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: metrics.cornerWidth, alignment: alignTrailing ? .trailing : .leading)
        .frame(minHeight: 48, alignment: alignTrailing ? .trailing : .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isDropTargeted ? quadrant.accentColor.opacity(isSpace ? 0.16 : 0.08) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isDropTargeted ? quadrant.accentColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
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

    @ViewBuilder
    private func headerTitle(titleInk: Color) -> some View {
        if isRenaming {
            TextField("标题", text: $renameDraft)
                .textFieldStyle(.plain)
                .focused($renameFocused)
                .multilineTextAlignment(alignTrailing ? .trailing : .leading)
                .font(.system(size: metrics.headerFont, weight: .semibold))
                .foregroundStyle(titleInk)
                .environment(\.colorScheme, isSpace ? .dark : .light)
                .frame(minWidth: 52, maxWidth: metrics.cornerWidth - 46)
                .onSubmit(commitRename)
                .onExitCommand { isRenaming = false }
                .onChange(of: renameFocused) { _, focused in
                    if !focused && isRenaming { commitRename() }
                }
        } else {
            Text(state.title(for: quadrant))
                .font(.system(size: metrics.headerFont, weight: .semibold))
                .foregroundStyle(titleInk)
                .lineLimit(1)
                .contentShape(Rectangle())
                .onTapGesture(perform: beginRename)
                .help("单击重命名")
        }
    }

    @ViewBuilder
    private var addButton: some View {
        if isHovered || showAddPopover {
            Button {
                showAddPopover = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSpace ? Color.white.opacity(0.84) : Palette.inkSecondary)
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(isSpace ? Color.white.opacity(0.16) : Palette.recessed))
            }
            .buttonStyle(.plain)
            .transition(.opacity)
            .popover(isPresented: $showAddPopover, arrowEdge: alignTrailing ? .leading : .trailing) {
                QuadrantQuickAddPopover(
                    state: state,
                    quadrant: quadrant,
                    onClose: { showAddPopover = false }
                )
            }
        }
    }

    private func cornerTaskRow(
        item: TaskItem,
        titleInk: Color,
        mutedInk: Color,
        urgentInk: Color,
        cbHitSize: CGFloat
    ) -> some View {
        let badge: (text: String, isUrgentColor: Bool)? = {
            guard let dateStr = item.date else { return nil }
            if state.clockMode == .countdown {
                guard let cd = DateFormatting.quadrantDayCountdown(from: state.todayString, to: dateStr) else {
                    return nil
                }
                return (cd.text, cd.isOverdue || cd.isToday)
            } else {
                return (DateFormatting.shortDateLabel(from: dateStr), dateStr < state.todayString)
            }
        }()

        let titleView = Text(item.title)
            .font(.system(size: metrics.titleFont, weight: .medium))
            .foregroundStyle(titleInk)
            .lineLimit(1)
            .onTapGesture { onEditItem(item) }

        let checkboxView = TactileCheckbox(
            isCompleted: item.isCompleted,
            accentColor: quadrant.accentColor,
            borderColor: quadrant.accentColor.opacity(0.6),
            size: metrics.checkboxSize,
            style: .circle,
            hitSize: cbHitSize,
            action: { state.toggleCompleted(item) }
        )

        return HStack(spacing: 4) {
            if !alignTrailing {
                checkboxView
                titleView
                if let badge {
                    Text(badge.text)
                        .font(.system(size: metrics.dateFont, weight: badge.isUrgentColor ? .medium : .regular, design: .monospaced))
                        .foregroundStyle(badge.isUrgentColor ? urgentInk : mutedInk)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                }
            } else {
                if let badge {
                    Text(badge.text)
                        .font(.system(size: metrics.dateFont, weight: badge.isUrgentColor ? .medium : .regular, design: .monospaced))
                        .foregroundStyle(badge.isUrgentColor ? urgentInk : mutedInk)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                }
                titleView
                checkboxView
            }
        }
        .draggable(item.id.uuidString)
        .contextMenu {
            Button("编辑…") { onEditItem(item) }
            Menu("移动到象限") {
                ForEach(QuadrantKind.allCases) { target in
                    Button(state.title(for: target)) {
                        state.moveItem(item, to: target)
                    }
                }
            }
            Menu("设置日期") {
                Button("今天") { state.rescheduleItem(item, toDate: state.todayString, preserveTime: true) }
                Button("明天") { state.rescheduleItem(item, toDate: DateFormatting.addingDays(1, to: state.todayString), preserveTime: true) }
                Button("清除日期") { state.rescheduleItem(item, toDate: nil, preserveTime: true) }
            }
            Button("标为完成") { state.toggleCompleted(item) }
            Divider()
            Button("删除", role: .destructive) { state.deleteItem(item) }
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

private struct QuietItemRow: View {
    let item: TaskItem
    let rightLabel: String?
    let isCountdownActive: Bool
    let isHighlighted: Bool
    var isSpace: Bool = false
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onToggleImportant: () -> Void
    let onDelete: () -> Void
    let onHover: (Bool) -> Void

    @State private var isRowHovered: Bool = false

    var body: some View {
        let accent = Palette.eventColor(for: item.colorKey)
        let isEnded = (rightLabel == "已结束")

        HStack(spacing: 6) {
            TactileCheckbox(
                isCompleted: item.isCompleted,
                accentColor: accent,
                borderColor: isSpace ? Color.white.opacity(0.32) : Palette.inkMuted.opacity(0.48),
                size: 16,
                style: .circle,
                action: onToggle
            )

            if item.isPointEvent {
                Circle()
                    .fill(accent.opacity(item.isCompleted ? 0.35 : 0.95))
                    .frame(width: 7, height: 7)
                    .padding(.horizontal, 1)
            } else if item.hasTimeRange {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(accent.opacity(item.isCompleted ? 0.35 : 0.95))
                    .frame(width: 3, height: 16)
            }

            HStack(spacing: 5) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(
                        item.isCompleted
                            ? (isSpace ? Color.white.opacity(0.36) : Palette.inkMuted)
                            : (isSpace ? Color.white.opacity(0.92) : Palette.ink)
                    )
                    .strikethrough(item.isCompleted, color: isSpace ? Color.white.opacity(0.32) : Palette.inkMuted.opacity(0.55))
                    .lineLimit(1)
                if item.isImportant && !item.isCompleted {
                    Circle()
                        .fill(isSpace ? Color(hex: 0xFF8C61) : Palette.accentWarm)
                        .frame(width: 4.5, height: 4.5)
                }
                if item.recurrence != .none {
                    Image(systemName: "repeat")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.42) : Palette.inkMuted)
                }
            }

            Spacer(minLength: 8)

            if let rightLabel {
                Text(rightLabel)
                    .font(.system(size: 11, weight: isCountdownActive && !isEnded ? .medium : .regular, design: .monospaced))
                    .foregroundStyle(
                        isCountdownActive
                            ? (isEnded
                                ? (isSpace ? Color.white.opacity(0.34) : Palette.inkMuted.opacity(0.75))
                                : (isSpace ? Color(hex: 0xFF9366) : Palette.accentWarm))
                            : (item.isCompleted
                                ? (isSpace ? Color.white.opacity(0.34) : Palette.inkMuted.opacity(0.7))
                                : (isSpace ? Color.white.opacity(0.62) : Palette.inkSecondary))
                    )
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    isHighlighted
                        ? accent.opacity(isSpace ? 0.20 : 0.08)
                        : (isRowHovered ? (isSpace ? Color.white.opacity(0.085) : Palette.recessed.opacity(0.85)) : Color.clear)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .animation(Motion.ringHover, value: isHighlighted)
        .onHover { hovering in
            withAnimation(Motion.snappy) { isRowHovered = hovering }
            onHover(hovering)
        }
        .contextMenu {
            Button("编辑…", action: onEdit)
            Button(item.isImportant ? "取消重要" : "标为重要", action: onToggleImportant)
            Button(item.isCompleted ? "恢复未完成" : "标为完成", action: onToggle)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}

/// Compact 4-slot routine preset bar shown above the routine inline editor during `isEditingRoutine`.
private struct RoutinePresetBar: View {
    @ObservedObject var state: AppState
    var isSpace: Bool = false

    @State private var showSavePopover: Bool = false
    @State private var newPresetName: String = ""
    @State private var renamingPreset: RoutinePreset? = nil
    @State private var renameText: String = ""

    var body: some View {
        let labelInk = isSpace ? Color.white.opacity(0.62) : Palette.inkSecondary
        let mutedInk = isSpace ? Color.white.opacity(0.42) : Palette.inkMuted
        let warmInk = isSpace ? Color(hex: 0xFF9366) : Palette.accentWarm

        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text("方案")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(labelInk)
                Text("\(state.routinePresets.count)/\(RoutinePreset.maxPresets)")
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(mutedInk)
            }
            .padding(.trailing, 2)

            if state.routinePresets.isEmpty {
                Text("可将当前作息存为方案以便快速切换")
                    .font(.system(size: 11.5))
                    .foregroundStyle(mutedInk)
                    .lineLimit(1)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(state.routinePresets) { preset in
                            let isActive = (state.activeRoutinePresetID == preset.id)
                            let isDirty = isActive && !state.doesCurrentRingMatch(preset)

                            HStack(spacing: 4) {
                                Button {
                                    withAnimation(Motion.cardSpring) {
                                        state.applyRoutinePreset(preset)
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        if isDirty {
                                            Circle()
                                                .fill(warmInk)
                                                .frame(width: 4.5, height: 4.5)
                                        }
                                        Text(preset.name)
                                            .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(
                                        isActive
                                            ? Color.white
                                            : (isSpace ? Color.white.opacity(0.80) : Palette.ink)
                                    )
                                }
                                .buttonStyle(.plain)

                                if isDirty {
                                    Button {
                                        withAnimation(Motion.snappy) {
                                            state.updateRoutinePreset(preset)
                                        }
                                    } label: {
                                        Text("更新")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(warmInk)
                                            .padding(.horizontal, 5.5)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(warmInk.opacity(0.16)))
                                    }
                                    .buttonStyle(.plain)
                                    .help("将当前圆环修改覆写至「\(preset.name)」")
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule().fill(
                                    isActive
                                        ? (isSpace ? Color.white.opacity(0.22) : Palette.darkCard)
                                        : (isSpace ? Color.white.opacity(0.08) : Palette.recessed)
                                )
                            )
                            .overlay(
                                Capsule().stroke(
                                    (isActive && isSpace) ? Color.white.opacity(0.26) : Color.clear,
                                    lineWidth: 0.75
                                )
                            )
                            .popover(
                                isPresented: Binding(
                                    get: { renamingPreset?.id == preset.id },
                                    set: { if !$0 { renamingPreset = nil } }
                                ),
                                arrowEdge: .top
                            ) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("重命名方案")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Palette.ink)
                                    TextField("方案名称", text: $renameText)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 13))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.recessed))
                                        .onSubmit {
                                            state.renameRoutinePreset(preset, to: renameText)
                                            renamingPreset = nil
                                        }
                                    HStack {
                                        Spacer()
                                        Button("取消") { renamingPreset = nil }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Palette.inkSecondary)
                                        Button("确定") {
                                            state.renameRoutinePreset(preset, to: renameText)
                                            renamingPreset = nil
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(Palette.darkCard))
                                    }
                                }
                                .padding(14)
                                .frame(width: 210)
                                .background(Palette.card)
                            }
                            .contextMenu {
                                Button("覆写为当前作息") {
                                    state.updateRoutinePreset(preset)
                                }
                                Button("重命名…") {
                                    renameText = preset.name
                                    renamingPreset = preset
                                }
                                Divider()
                                Button("删除方案", role: .destructive) {
                                    state.deleteRoutinePreset(preset)
                                }
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            if state.routinePresets.count < RoutinePreset.maxPresets {
                Button {
                    newPresetName = "方案 \(state.routinePresets.count + 1)"
                    showSavePopover = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("保存方案")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(isSpace ? Color.white.opacity(0.88) : Palette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(isSpace ? Color.white.opacity(0.14) : Palette.recessed))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showSavePopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("保存当前作息为方案")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        TextField("例如：工作日 / 周末", text: $newPresetName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.recessed))
                            .onSubmit {
                                if state.saveCurrentAsNewRoutinePreset(name: newPresetName) {
                                    showSavePopover = false
                                }
                            }
                        HStack {
                            Spacer()
                            Button("取消") { showSavePopover = false }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.inkSecondary)
                            Button("保存") {
                                if state.saveCurrentAsNewRoutinePreset(name: newPresetName) {
                                    showSavePopover = false
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Palette.darkCard))
                        }
                    }
                    .padding(14)
                    .frame(width: 220)
                    .background(Palette.card)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .adaptiveSheet(isSpace: isSpace, cornerRadius: 15)
    }
}

/// Sleek single-row inline bar displayed below the 24h ring during direct-manipulation routine editing.
private struct RoutineInlineControlBar: View {
    @ObservedObject var state: AppState
    var isSpace: Bool = false
    private let iconOptions = ["moon.stars", "sunrise", "laptopcomputer", "cup.and.saucer", "square.grid.2x2", "book.closed", "moon", "figure.run"]

    private var selectedIndex: Int? {
        guard let id = state.selectedRoutineID else { return nil }
        return state.routineBlocks.firstIndex { $0.id == id }
    }

    var body: some View {
        HStack(spacing: 10) {
            if let idx = selectedIndex {
                let block = state.routineBlocks[idx]

                // Mineral color dots
                HStack(spacing: 5) {
                    ForEach(Palette.routineColorOptions, id: \.key) { opt in
                        let sel = (block.colorKey == opt.key)
                        Button {
                            var copy = state.routineBlocks
                            copy[idx].colorKey = opt.key
                            withAnimation(Motion.snappy) { state.routineBlocks = copy }
                            state.saveRoutines(copy)
                        } label: {
                            Circle()
                                .fill(isSpace ? Palette.spaceRoutineColor(for: opt.key) : Palette.routineColor(for: opt.key))
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle()
                                        .stroke(
                                            isSpace
                                                ? (sel ? Color.white.opacity(0.85) : Color.white.opacity(0.24))
                                                : (sel ? Palette.ink.opacity(0.65) : Palette.routineInk(for: opt.key).opacity(0.25)),
                                            lineWidth: sel ? 1.5 : 0.8
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Rectangle().fill(isSpace ? Color.white.opacity(0.14) : Palette.hairline).frame(width: 1, height: 16)

                // Inline name editor
                TextField("名称", text: Binding(
                    get: { state.routineBlocks.indices.contains(idx) ? state.routineBlocks[idx].title : "" },
                    set: { newVal in
                        guard state.routineBlocks.indices.contains(idx) else { return }
                        state.routineBlocks[idx].title = newVal
                    }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isSpace ? Color.white.opacity(0.92) : Palette.ink)
                .environment(\.colorScheme, isSpace ? .dark : .light)
                .frame(minWidth: 70, maxWidth: 110)
                .onSubmit {
                    state.saveRoutines(state.routineBlocks)
                }

                // Compact icon menu
                Menu {
                    ForEach(iconOptions, id: \.self) { sym in
                        Button {
                            var copy = state.routineBlocks
                            copy[idx].icon = sym
                            state.routineBlocks = copy
                            state.saveRoutines(copy)
                        } label: {
                            Image(systemName: sym)
                        }
                    }
                } label: {
                    Image(systemName: block.icon)
                        .font(.system(size: 12))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.80) : Palette.inkSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(isSpace ? Color.white.opacity(0.12) : Palette.recessed))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24)

                Spacer(minLength: 4)

                // Split selected block into two halves
                Button {
                    splitBlock(at: idx)
                } label: {
                    Text("拆分")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.82) : Palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(isSpace ? Color.white.opacity(0.12) : Palette.recessed))
                }
                .buttonStyle(.plain)
                .disabled(block.durationMinutes < 60)

                Button {
                    deleteBlock(at: idx)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(isSpace ? Color.white.opacity(0.65) : Palette.inkMuted)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(isSpace ? Color.white.opacity(0.12) : Palette.recessed))
                }
                .buttonStyle(.plain)
                .help("删除时段")
            } else {
                Text("点击圆环上的色块选中并拖拽端点；点击空白处添加")
                    .font(.system(size: 12))
                    .foregroundStyle(isSpace ? Color.white.opacity(0.68) : Palette.inkSecondary)
                Spacer()
            }

            Button {
                state.resetDefaultRoutines()
                state.selectedRoutineID = state.routineBlocks.first?.id
            } label: {
                Text("重置")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isSpace ? Color.white.opacity(0.55) : Palette.inkMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .adaptiveSheet(isSpace: isSpace, cornerRadius: 16)
    }

    private func splitBlock(at idx: Int) {
        let block = state.routineBlocks[idx]
        guard block.durationMinutes >= 60 else { return }
        let mid = Int((Double(block.startMinute + block.endMinute) / 2.0 / 15.0).rounded()) * 15
        guard mid - block.startMinute >= 30 && block.endMinute - mid >= 30 else { return }
        var copy = state.routineBlocks
        copy[idx].endMinute = mid
        let second = RoutineBlock(
            title: "新时段",
            startMinute: mid,
            endMinute: block.endMinute,
            colorKey: "rest",
            icon: "circle",
            sortOrder: idx + 1
        )
        copy.insert(second, at: idx + 1)
        withAnimation(Motion.snappy) {
            state.routineBlocks = copy
            state.selectedRoutineID = second.id
        }
        state.saveRoutines(copy)
    }

    private func deleteBlock(at idx: Int) {
        var copy = state.routineBlocks
        guard copy.count > 1 else { return }
        copy.remove(at: idx)
        withAnimation(Motion.snappy) {
            state.routineBlocks = copy
            state.selectedRoutineID = copy.first?.id
        }
        state.saveRoutines(copy)
    }
}
