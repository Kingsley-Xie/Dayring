import SwiftUI
import DaylineCore

struct AnniversaryEditorSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let existingItem: AnniversaryItem?

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var calendarKind: AnniversaryCalendarKind = .solar
    @State private var mode: AnniversaryMode = .countdown
    @State private var yearText: String = "2027"
    @State private var monthText: String = "1"
    @State private var dayText: String = "1"
    @State private var isLeapMonth: Bool = false
    @State private var repeatsYearly: Bool = true
    @State private var isPinned: Bool = false
    @State private var colorKey: String = "terracotta"
    @State private var errorMessage: String? = nil
    @State private var showPinConfirmAlert: Bool = false

    init(state: AppState, existingItem: AnniversaryItem? = nil) {
        self.state = state
        self.existingItem = existingItem
    }

    private var livePreview: AnniversaryEvaluation? {
        guard let y = Int(yearText), let m = Int(monthText), let d = Int(dayText),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        let draft = AnniversaryItem(
            title: title,
            calendarKind: calendarKind,
            mode: mode,
            year: y,
            month: m,
            day: d,
            isLeapMonth: calendarKind == .lunar && isLeapMonth,
            repeatsYearly: repeatsYearly
        )
        return AnniversaryEngine.evaluate(draft, relativeTo: state.now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(existingItem == nil ? "新建纪念日" : "编辑纪念日")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 12) {
                TextField("名称", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.card))
                    .onSubmit(save)

                HStack(spacing: 10) {
                    Text("类型")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    segmentedPicker(
                        options: [(AnniversaryMode.countdown, "倒数日"), (AnniversaryMode.countup, "正数日")],
                        selection: $mode
                    )

                    Spacer()

                    segmentedPicker(
                        options: [(AnniversaryCalendarKind.solar, "公历"), (AnniversaryCalendarKind.lunar, "农历")],
                        selection: $calendarKind
                    )
                }

                HStack(spacing: 8) {
                    Text("日期")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    numField("年", text: $yearText, width: 64)
                    Text("年").font(.system(size: 12)).foregroundStyle(Palette.inkSecondary)
                    numField("月", text: $monthText, width: 44)
                    Text("月").font(.system(size: 12)).foregroundStyle(Palette.inkSecondary)
                    numField("日", text: $dayText, width: 44)
                    Text("日").font(.system(size: 12)).foregroundStyle(Palette.inkSecondary)

                    Spacer()

                    if calendarKind == .lunar {
                        toggleChip("闰月", isOn: $isLeapMonth)
                    }
                }

                if let preview = livePreview {
                    HStack(spacing: 8) {
                        Text(preview.displayDateText)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                        if let lunar = preview.lunarBadgeText {
                            Text(lunar)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.inkMuted)
                        }
                        Spacer()
                        Text(preview.isToday ? "今天" : "\(abs(preview.dayCount)) 天")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Palette.eventColor(for: colorKey))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.recessed.opacity(0.7)))
                }

                HStack(spacing: 8) {
                    Text("选项")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    toggleChip("每年重复", isOn: $repeatsYearly)
                    toggleChip("置顶", isOn: $isPinned)

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(Palette.eventColorOptions, id: \.key) { opt in
                            let selected = (colorKey == opt.key)
                            Button {
                                withAnimation(Motion.snappy) { colorKey = opt.key }
                            } label: {
                                Circle()
                                    .fill(opt.color)
                                    .frame(width: 14, height: 14)
                                    .overlay(
                                        Circle()
                                            .stroke(Palette.ink.opacity(0.65), lineWidth: selected ? 1.5 : 0)
                                            .padding(-2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if isPinned {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5))
                        Text("开启置顶后，顶部主卡片将固定显示此项，不再自动切换为最近的纪念日")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Palette.accentWarm.opacity(0.92))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 44)
                    .transition(.opacity)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.accentWarm)
            }

            HStack {
                if let existingItem {
                    Button("删除") {
                        state.deleteAnniversary(existingItem)
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xC64545))
                }

                Spacer()

                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)

                Button("保存", action: save)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(title.trimmingCharacters(in: .whitespaces).isEmpty ? Palette.inkMuted.opacity(0.45) : Palette.darkCard))
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 448)
        .background(Palette.canvas)
        .onAppear(perform: loadInitial)
        .alert("确认置顶此纪念日？", isPresented: $showPinConfirmAlert) {
            Button("取消", role: .cancel) {}
            Button("确认并保存") {
                performSave(didPinNow: true)
            }
        } message: {
            Text("手动置顶后，顶部主纪念日将固定显示「\(title.trimmingCharacters(in: .whitespacesAndNewlines))」，不再自动切换为最近的纪念日。")
        }
    }

    private func segmentedPicker<T: Hashable>(options: [(T, String)], selection: Binding<T>) -> some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let selected = (selection.wrappedValue == value)
                Button {
                    withAnimation(Motion.snappy) { selection.wrappedValue = value }
                } label: {
                    Text(label)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(selected ? Palette.card : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(Capsule().fill(Palette.recessed))
    }

    private func numField(_ placeholder: String, text: Binding<String>, width: CGFloat) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: .monospaced))
            .multilineTextAlignment(.center)
            .frame(width: width)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
    }

    private func toggleChip(_ label: String, isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation(Motion.snappy) { isOn.wrappedValue.toggle() }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: isOn.wrappedValue ? .semibold : .medium))
                .foregroundStyle(isOn.wrappedValue ? Color.white : Palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(isOn.wrappedValue ? Palette.darkCard : Palette.recessed))
        }
        .buttonStyle(.plain)
    }

    private func loadInitial() {
        if let item = existingItem {
            title = item.title
            notes = item.notes
            calendarKind = item.calendarKind
            mode = item.mode
            yearText = "\(item.year)"
            monthText = "\(item.month)"
            dayText = "\(item.day)"
            isLeapMonth = item.isLeapMonth
            repeatsYearly = item.repeatsYearly
            isPinned = item.isPinned
            colorKey = item.colorKey
        } else {
            let comps = Calendar.current.dateComponents([.year, .month, .day], from: state.now)
            yearText = "\(comps.year ?? 2026)"
            monthText = "\(comps.month ?? 12)"
            dayText = "\(comps.day ?? 25)"
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let y = Int(yearText), (1900...2100).contains(y),
              let m = Int(monthText), (1...12).contains(m),
              let d = Int(dayText), (1...31).contains(d) else {
            errorMessage = "请输入有效日期"
            return
        }
        if isPinned && (existingItem?.isPinned != true) {
            showPinConfirmAlert = true
            return
        }
        performSave(didPinNow: false)
    }

    private func performSave(didPinNow: Bool) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let y = Int(yearText), (1900...2100).contains(y),
              let m = Int(monthText), (1...12).contains(m),
              let d = Int(dayText), (1...31).contains(d) else {
            return
        }
        if var existing = existingItem {
            existing.title = trimmed
            existing.notes = notes
            existing.calendarKind = calendarKind
            existing.mode = mode
            existing.year = y
            existing.month = m
            existing.day = d
            existing.isLeapMonth = calendarKind == .lunar && isLeapMonth
            existing.repeatsYearly = repeatsYearly
            existing.isPinned = isPinned
            existing.colorKey = colorKey
            state.updateAnniversary(existing)
        } else {
            let created = AnniversaryItem(
                title: trimmed,
                notes: notes,
                calendarKind: calendarKind,
                mode: mode,
                year: y,
                month: m,
                day: d,
                isLeapMonth: calendarKind == .lunar && isLeapMonth,
                repeatsYearly: repeatsYearly,
                colorKey: colorKey,
                isPinned: isPinned
            )
            state.addAnniversary(created)
        }
        if didPinNow {
            state.showToast("已置顶「\(trimmed)」，将不再自动切换为最近")
        }
        dismiss()
    }
}
