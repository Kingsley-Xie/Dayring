import SwiftUI
import DaylineCore

private enum AnniversaryFilter: String, CaseIterable {
    case all = "全部"
    case countdown = "倒数日"
    case countup = "正数日"
}

private struct YearDotMatrixData {
    let year: Int
    let totalDays: Int
    let todayIndex: Int
    let elapsedDays: Int
    let remainingDays: Int
    let percentPassed: Int
    let dayAnniversaries: [Int: [AnniversaryItem]]
    let calendar: Calendar

    static func build(now: Date, anniversaries: [AnniversaryItem]) -> YearDotMatrixData {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let year = cal.component(.year, from: now)
        let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
        let totalDays = cal.range(of: .day, in: .year, for: jan1)?.count ?? 365
        let todayDayOfYear = cal.ordinality(of: .day, in: .year, for: now) ?? 1
        let todayIndex = max(0, min(totalDays - 1, todayDayOfYear - 1))
        let elapsedDays = todayIndex + 1
        let remainingDays = max(0, totalDays - elapsedDays)
        let percentPassed = Int((Double(elapsedDays) / Double(totalDays) * 100.0).rounded(.down))

        var nonRepeatingByDate: [String: [AnniversaryItem]] = [:]
        var repeatingSolarByMD: [Int: [AnniversaryItem]] = [:]
        var repeatingLunar: [AnniversaryItem] = []

        for item in anniversaries {
            if item.repeatsYearly {
                if item.calendarKind == .solar {
                    let isLeapYear = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
                    let m = item.month
                    let d = (item.month == 2 && item.day == 29 && !isLeapYear) ? 28 : item.day
                    repeatingSolarByMD[m * 100 + d, default: []].append(item)
                } else {
                    repeatingLunar.append(item)
                }
            } else {
                let eval = AnniversaryEngine.evaluate(item, relativeTo: now, calendar: cal)
                if eval.resolvedGregorianDate.hasPrefix(String(format: "%04d-", year)) {
                    nonRepeatingByDate[eval.resolvedGregorianDate, default: []].append(item)
                }
            }
        }

        var map: [Int: [AnniversaryItem]] = [:]
        for idx in 0..<totalDays {
            guard let date = cal.date(byAdding: .day, value: idx, to: jan1) else { continue }
            var matched: [AnniversaryItem] = []
            let comps = cal.dateComponents([.month, .day], from: date)
            if let m = comps.month, let d = comps.day {
                if let solarMatches = repeatingSolarByMD[m * 100 + d] {
                    matched.append(contentsOf: solarMatches)
                }
                if !nonRepeatingByDate.isEmpty {
                    let key = String(format: "%04d-%02d-%02d", year, m, d)
                    if let exactMatches = nonRepeatingByDate[key] {
                        matched.append(contentsOf: exactMatches)
                    }
                }
            }
            if !repeatingLunar.isEmpty {
                let lc = AnniversaryEngine.lunarComponents(for: date, timeZone: cal.timeZone)
                for item in repeatingLunar {
                    if lc.month == item.month && lc.day == item.day && lc.isLeapMonth == item.isLeapMonth {
                        matched.append(item)
                    }
                }
            }
            if !matched.isEmpty {
                map[idx] = matched
            }
        }

        return YearDotMatrixData(
            year: year,
            totalDays: totalDays,
            todayIndex: todayIndex,
            elapsedDays: elapsedDays,
            remainingDays: remainingDays,
            percentPassed: percentPassed,
            dayAnniversaries: map,
            calendar: cal
        )
    }

    func date(forDayIndex idx: Int) -> Date? {
        guard let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }
        return calendar.date(byAdding: .day, value: idx, to: jan1)
    }
}

private struct YearDotMatrixSection: View {
    let data: YearDotMatrixData
    @State private var hoveredIndex: Int? = nil

    private let columns = 37
    private var rows: Int {
        Int(ceil(Double(data.totalDays) / Double(columns)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(data.percentPassed)%")
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText())
                    Text("已过")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                    Text(String(data.year))
                        .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(Palette.inkMuted)
                        .padding(.leading, 2)
                }

                Spacer(minLength: 8)

                rightStatusPill
            }

            GeometryReader { geo in
                let padX: CGFloat = 3
                let padY: CGFloat = 8
                let availW = max(1, geo.size.width - padX * 2)
                let availH = max(1, geo.size.height - padY * 2)
                let stepX = columns > 1 ? availW / CGFloat(columns - 1) : 0
                let stepY = rows > 1 ? availH / CGFloat(rows - 1) : 0
                let baseRadius = max(1.85, min(2.9, min(stepX, stepY) * 0.28))

                Canvas { context, _ in
                    for idx in 0..<data.totalDays {
                        let col = idx % columns
                        let row = idx / columns
                        let cx = padX + CGFloat(col) * stepX
                        let cy = padY + CGFloat(row) * stepY

                        let isHovered = (hoveredIndex == idx)
                        let isToday = (idx == data.todayIndex)
                        let isPast = (idx < data.todayIndex)
                        let items = data.dayAnniversaries[idx]
                        let hasAnniv = (items != nil && !(items!.isEmpty))

                        let radius: CGFloat = {
                            var r = baseRadius
                            if hasAnniv { r += 0.75 }
                            if isHovered { r *= 1.45 }
                            return r
                        }()

                        let fillColor: Color = {
                            if let first = items?.first {
                                return Palette.eventColor(for: first.colorKey)
                            }
                            if isToday {
                                return Palette.ink.opacity(0.88)
                            }
                            if isPast {
                                return Palette.ink.opacity(0.56)
                            }
                            return Palette.inkMuted.opacity(0.24)
                        }()

                        if isHovered {
                            let haloR = radius + 2.4
                            let haloRect = CGRect(x: cx - haloR, y: cy - haloR, width: haloR * 2, height: haloR * 2)
                            context.fill(Path(ellipseIn: haloRect), with: .color(fillColor.opacity(0.20)))
                        }

                        if isToday {
                            let ringR = radius + 1.9
                            let ringRect = CGRect(x: cx - ringR, y: cy - ringR, width: ringR * 2, height: ringR * 2)
                            context.stroke(Path(ellipseIn: ringRect), with: .color(Palette.accentWarm.opacity(0.85)), lineWidth: 1.2)
                        }

                        let dotRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: dotRect), with: .color(fillColor))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        guard stepX > 0.5, stepY > 0.5 else { return }
                        let col = Int(((loc.x - padX) / stepX).rounded())
                        let row = Int(((loc.y - padY) / stepY).rounded())
                        guard col >= 0 && col < columns && row >= 0 && row < rows else {
                            if hoveredIndex != nil { hoveredIndex = nil }
                            return
                        }
                        let idx = row * columns + col
                        guard idx >= 0 && idx < data.totalDays else {
                            if hoveredIndex != nil { hoveredIndex = nil }
                            return
                        }
                        let cx = padX + CGFloat(col) * stepX
                        let cy = padY + CGFloat(row) * stepY
                        let dist = hypot(loc.x - cx, loc.y - cy)
                        let maxHit = max(stepX, stepY) * 0.65
                        let next = dist <= maxHit ? idx : nil
                        if next != hoveredIndex {
                            hoveredIndex = next
                        }
                    case .ended:
                        if hoveredIndex != nil {
                            hoveredIndex = nil
                        }
                    }
                }
            }
            .frame(height: 116)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
    }

    @ViewBuilder
    private var rightStatusPill: some View {
        Group {
            if let idx = hoveredIndex, let date = data.date(forDayIndex: idx) {
                let comps = data.calendar.dateComponents([.month, .day], from: date)
                let dateText = "\(comps.month ?? 1)月\(comps.day ?? 1)日"
                if let items = data.dayAnniversaries[idx], let first = items.first {
                    let accent = Palette.eventColor(for: first.colorKey)
                    let extra = items.count > 1 ? " 等\(items.count)项" : ""
                    HStack(spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text("\(dateText) · \(first.title)\(extra)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(accent.opacity(0.12)))
                    .transition(.opacity)
                } else {
                    let tag = idx == data.todayIndex ? "今天" : (idx < data.todayIndex ? "已过" : "未到")
                    Text("\(dateText) · \(tag)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Palette.recessed))
                        .transition(.opacity)
                }
            } else {
                Text("剩 \(data.remainingDays) 天")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(Palette.recessed))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.14), value: hoveredIndex)
    }
}

struct AnniversaryView: View {
    @ObservedObject var state: AppState
    @Namespace private var filterNS

    @State private var filter: AnniversaryFilter = .all
    @State private var showCreateSheet: Bool = false
    @State private var editingItem: AnniversaryItem? = nil
    @State private var pendingPinItem: AnniversaryItem? = nil

    private var filteredItems: [AnniversaryItem] {
        state.anniversaries.filter { item in
            switch filter {
            case .all: return true
            case .countdown: return item.mode == .countdown
            case .countup: return item.mode == .countup
            }
        }
    }

    private func nearestOrderKey(for item: AnniversaryItem) -> Int {
        let eval = AnniversaryEngine.evaluate(item, relativeTo: state.now)
        if eval.isToday { return 0 }
        if item.mode == .countdown {
            return eval.dayCount >= 0 ? eval.dayCount : (100_000 + abs(eval.dayCount))
        } else {
            if let next = eval.nextYearlyDaysRemaining, next >= 0 {
                return next
            }
            return 200_000 + abs(eval.dayCount)
        }
    }

    private var sortedFilteredItems: [AnniversaryItem] {
        filteredItems.sorted { a, b in
            let ka = nearestOrderKey(for: a)
            let kb = nearestOrderKey(for: b)
            if ka != kb { return ka < kb }
            return a.title < b.title
        }
    }

    private var heroItem: AnniversaryItem? {
        let list = sortedFilteredItems
        if let pinned = list.first(where: \.isPinned) { return pinned }
        return list.first
    }

    private var gridItems: [AnniversaryItem] {
        guard let hero = heroItem else { return [] }
        return sortedFilteredItems.filter { $0.id != hero.id }
    }

    var body: some View {
        VStack(spacing: 20) {
            // Minimal header
            HStack(alignment: .center) {
                Text("纪念日")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .tracking(-0.4)

                Spacer()

                HStack(spacing: 2) {
                    ForEach(AnniversaryFilter.allCases, id: \.self) { f in
                        let selected = (filter == f)
                        Button {
                            withAnimation(Motion.snappy) { filter = f }
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(Color.white)
                                            .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
                                            .matchedGeometryEffect(id: "annivFilterPill", in: filterNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(Palette.recessed))

                Button {
                    showCreateSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.darkCard))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
                .help("新建纪念日 (⌘N)")
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    topOverviewCard(hero: heroItem)

                    if !gridItems.isEmpty {
                        let columns = [
                            GridItem(.flexible(), spacing: 16),
                            GridItem(.flexible(), spacing: 16)
                        ]
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(gridItems) { item in
                                anniversaryCard(for: item)
                            }
                        }
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .sheet(isPresented: $showCreateSheet) {
            AnniversaryEditorSheet(state: state)
        }
        .sheet(item: $editingItem) { item in
            AnniversaryEditorSheet(state: state, existingItem: item)
        }
        .alert(
            "设为置顶纪念日？",
            isPresented: Binding(
                get: { pendingPinItem != nil },
                set: { if !$0 { pendingPinItem = nil } }
            ),
            presenting: pendingPinItem
        ) { item in
            Button("取消", role: .cancel) {
                pendingPinItem = nil
            }
            Button("确认置顶") {
                state.toggleAnniversaryPinned(item)
                state.showToast("已置顶「\(item.title)」，将不再自动切换为最近")
                pendingPinItem = nil
            }
        } message: { item in
            Text("手动置顶后，顶部主纪念日将固定显示「\(item.title)」，不再自动切换为最近的纪念日。你可以随时取消置顶恢复自动切换。")
        }
    }

    private func topOverviewCard(hero: AnniversaryItem?) -> some View {
        let matrixData = YearDotMatrixData.build(now: state.now, anniversaries: state.anniversaries)

        return HStack(alignment: .center, spacing: 0) {
            YearDotMatrixSection(data: matrixData)
                .frame(maxWidth: .infinity)

            Rectangle()
                .fill(Palette.hairline)
                .frame(width: 1)
                .padding(.vertical, 24)

            Group {
                if let hero {
                    heroContent(for: hero)
                } else {
                    VStack(spacing: 10) {
                        Text("尚无纪念日")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Palette.inkMuted)
                        Button {
                            showCreateSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("新建纪念日")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Palette.recessed))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 22)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .paperSheet(cornerRadius: 24)
    }

    private func heroContent(for item: AnniversaryItem) -> some View {
        let eval = AnniversaryEngine.evaluate(item, relativeTo: state.now)
        let accent = Palette.eventColor(for: item.colorKey)

        return HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(accent)
                        .frame(width: 7.5, height: 7.5)
                    Text(item.mode == .countdown ? "倒数日" : "正数日")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                    if item.repeatsYearly {
                        Image(systemName: "repeat")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.inkMuted)
                    }
                    if item.isPinned {
                        HStack(spacing: 3) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                            Text("已置顶")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(accent.opacity(0.88))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(accent.opacity(0.10)))
                    }
                }

                Text(item.title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .tracking(-0.4)
                    .lineLimit(2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(eval.displayDateText)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Palette.inkSecondary)
                    if let lunar = eval.lunarBadgeText {
                        Text(lunar)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(mainNumberText(eval: eval))
                        .font(.system(size: 48, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(eval.isToday ? accent : Palette.ink)
                        .contentTransition(.numericText())
                    if !eval.isToday {
                        Text("天")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                Text(subtitleCountText(item: item, eval: eval))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { editingItem = item }
        .contextMenu {
            anniversaryMenu(for: item)
        }
    }

    private func anniversaryCard(for item: AnniversaryItem) -> some View {
        let eval = AnniversaryEngine.evaluate(item, relativeTo: state.now)
        let accent = Palette.eventColor(for: item.colorKey)

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(accent).frame(width: 6.5, height: 6.5)
                    Text(item.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if item.repeatsYearly {
                        Image(systemName: "repeat")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Palette.inkMuted)
                    }
                }

                HStack(spacing: 7) {
                    Text(eval.displayDateText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Palette.inkSecondary)
                    if let lunar = eval.lunarBadgeText, item.calendarKind == .lunar {
                        Text(lunar)
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(mainNumberText(eval: eval))
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(eval.isToday ? accent : Palette.ink)
                    if !eval.isToday {
                        Text("天")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                Text(subtitleCountText(item: item, eval: eval))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .paperSheet(cornerRadius: 18)
        .contentShape(Rectangle())
        .onTapGesture { editingItem = item }
        .contextMenu {
            anniversaryMenu(for: item)
        }
    }

    @ViewBuilder
    private func anniversaryMenu(for item: AnniversaryItem) -> some View {
        if item.isPinned {
            Button("取消置顶") {
                state.toggleAnniversaryPinned(item)
                state.showToast("已取消置顶，将自动显示最近的纪念日")
            }
        } else {
            Button("设为置顶") {
                pendingPinItem = item
            }
        }
        Button("编辑…") { editingItem = item }
        Divider()
        Button("删除", role: .destructive) {
            state.deleteAnniversary(item)
        }
    }

    private func mainNumberText(eval: AnniversaryEvaluation) -> String {
        if eval.isToday { return "今天" }
        return "\(abs(eval.dayCount))"
    }

    private func subtitleCountText(item: AnniversaryItem, eval: AnniversaryEvaluation) -> String {
        if eval.isToday {
            return "就是今天"
        }
        if item.mode == .countdown {
            return eval.dayCount > 0 ? "还有" : "已过"
        } else {
            if let next = eval.nextYearlyDaysRemaining, next > 0 {
                return "已经 · 下次 \(next) 天"
            }
            return eval.dayCount > 0 ? "已经" : "还有"
        }
    }
}
