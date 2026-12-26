import SwiftUI
import DayringCore

struct ItemEditorSheet: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let existingItem: TaskItem?
    let initialDate: String?
    let initialEndDate: String?
    let initialStartMinute: Int?
    let initialEndMinute: Int?
    let initialImportant: Bool
    let initialUrgent: Bool

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var dateText: String = ""
    @State private var endDateText: String = ""
    @State private var hasDate: Bool = true
    @State private var isMultiDay: Bool = false
    @State private var timeMode: DraftTimeMode = .range
    @State private var startText: String = "09:00"
    @State private var endText: String = "10:00"
    @State private var colorKey: String = "terracotta"
    @State private var isImportant: Bool = false
    @State private var isUrgent: Bool = false
    @State private var recurrence: RecurrenceRule = .none
    @State private var errorMessage: String? = nil

    init(
        state: AppState,
        existingItem: TaskItem? = nil,
        initialDate: String? = nil,
        initialEndDate: String? = nil,
        initialStartMinute: Int? = nil,
        initialEndMinute: Int? = nil,
        initialImportant: Bool = false,
        initialUrgent: Bool = false
    ) {
        self.state = state
        self.existingItem = existingItem
        self.initialDate = initialDate
        self.initialEndDate = initialEndDate
        self.initialStartMinute = initialStartMinute
        self.initialEndMinute = initialEndMinute
        self.initialImportant = initialImportant
        self.initialUrgent = initialUrgent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(existingItem == nil ? "新建" : "编辑")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Palette.recessed))
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 12) {
                TextField("标题", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.card))
                    .onSubmit(save)

                TextField("备注", text: $notes)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.card))

                // Date & optional multi-day end date row
                HStack(spacing: 8) {
                    Text("日期")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    if hasDate {
                        TextField("YYYY-MM-DD", text: $dateText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(width: 96)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))

                        if isMultiDay {
                            Text("–")
                                .foregroundStyle(Palette.inkMuted)
                            TextField("YYYY-MM-DD", text: $endDateText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 96)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
                        }
                    } else {
                        Text("无日期")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.inkMuted)
                    }

                    Spacer()

                    if hasDate {
                        quickDateChip(isMultiDay ? "单日" : "跨天") {
                            withAnimation(Motion.snappy) {
                                isMultiDay.toggle()
                                if isMultiDay && (endDateText.isEmpty || endDateText <= dateText) {
                                    endDateText = DateFormatting.addingDays(1, to: dateText)
                                }
                            }
                        }
                    } else {
                        quickDateChip("今天") {
                            hasDate = true
                            dateText = state.todayString
                        }
                    }
                    quickDateChip(hasDate ? "清除" : "明天") {
                        if hasDate {
                            hasDate = false
                            isMultiDay = false
                        } else {
                            hasDate = true
                            dateText = DateFormatting.addingDays(1, to: state.todayString)
                        }
                    }
                }

                // Time mode & inputs
                HStack(spacing: 8) {
                    Text("时间")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    HStack(spacing: 2) {
                        ForEach(DraftTimeMode.allCases, id: \.self) { mode in
                            let selected = (timeMode == mode)
                            Button {
                                withAnimation(Motion.snappy) { timeMode = mode }
                            } label: {
                                Text(mode.rawValue)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(selected ? Palette.card : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2.5)
                    .background(Capsule().fill(Palette.recessed))

                    Spacer()

                    if timeMode != .none {
                        TextField("09:00", text: $startText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .multilineTextAlignment(.center)
                            .frame(width: 52)
                            .padding(.vertical, 4.5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))

                        if timeMode == .range {
                            Text("–")
                                .foregroundStyle(Palette.inkMuted)
                            TextField("10:00", text: $endText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .frame(width: 52)
                                .padding(.vertical, 4.5)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
                        }
                    }
                }

                // Color & Quadrant attributes
                HStack(spacing: 8) {
                    Text("属性")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    attributeToggle("重要", isOn: $isImportant, activeColor: Palette.accentWarm)
                    attributeToggle("紧急", isOn: $isUrgent, activeColor: Color(hex: 0x3B6FBE))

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
                            .help(opt.label)
                        }
                    }
                }
                // Recurrence row
                HStack(spacing: 8) {
                    Text("重复")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 36, alignment: .leading)

                    HStack(spacing: 2) {
                        ForEach(RecurrenceRule.allCases, id: \.self) { rule in
                            let selected = (recurrence == rule)
                            Button {
                                withAnimation(Motion.snappy) { recurrence = rule }
                            } label: {
                                Text(rule.displayName)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(selected ? Palette.card : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2.5)
                    .background(Capsule().fill(Palette.recessed))

                    Spacer()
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
                        state.deleteItem(existingItem)
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xC64545))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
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
        .frame(width: 468)
        .background(Palette.canvas)
        .onAppear(perform: loadInitial)
    }

    private func quickDateChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(Palette.recessed))
    }

    private func attributeToggle(_ label: String, isOn: Binding<Bool>, activeColor: Color) -> some View {
        Button {
            withAnimation(Motion.snappy) { isOn.wrappedValue.toggle() }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: isOn.wrappedValue ? .semibold : .medium))
                .foregroundStyle(isOn.wrappedValue ? Color.white : Palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(isOn.wrappedValue ? activeColor : Palette.recessed))
        }
        .buttonStyle(.plain)
    }

    private func loadInitial() {
        if let item = existingItem {
            title = item.title
            notes = item.notes
            if let d = item.date {
                hasDate = true
                dateText = d
                if let ed = item.endDate, ed > d {
                    isMultiDay = true
                    endDateText = ed
                } else {
                    isMultiDay = false
                    endDateText = DateFormatting.addingDays(1, to: d)
                }
            } else {
                hasDate = false
                dateText = state.todayString
                endDateText = DateFormatting.addingDays(1, to: state.todayString)
            }
            if item.hasTimeRange, let s = item.startMinute, let e = item.endMinute {
                timeMode = .range
                startText = DateFormatting.formatMinute(s)
                endText = DateFormatting.formatMinute(e)
            } else if item.isPointEvent, let s = item.startMinute {
                timeMode = .point
                startText = DateFormatting.formatMinute(s)
                endText = DateFormatting.formatMinute(min(1440, s + 60))
            } else {
                timeMode = .none
                startText = "09:00"
                endText = "10:00"
            }
            colorKey = item.colorKey
            isImportant = item.isImportant
            isUrgent = item.isUrgent
            recurrence = item.recurrence
        } else {
            let startD = initialDate ?? state.selectedDate
            hasDate = true
            dateText = startD
            if let ed = initialEndDate, ed > startD {
                isMultiDay = true
                endDateText = ed
            } else {
                isMultiDay = false
                endDateText = DateFormatting.addingDays(1, to: startD)
            }
            if let s = initialStartMinute {
                if let e = initialEndMinute, e != s {
                    timeMode = .range
                    startText = DateFormatting.formatMinute(s)
                    endText = DateFormatting.formatMinute(e)
                } else {
                    timeMode = .point
                    startText = DateFormatting.formatMinute(s)
                    endText = DateFormatting.formatMinute(min(1440, s + 60))
                }
            } else {
                timeMode = .none
            }
            isImportant = initialImportant
            isUrgent = initialUrgent
            recurrence = .none
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var finalDate: String? = nil
        var finalEndDate: String? = nil
        if hasDate {
            let dTrim = dateText.trimmingCharacters(in: .whitespaces)
            guard DateFormatting.date(from: dTrim) != nil else {
                errorMessage = "日期格式需为 YYYY-MM-DD"
                return
            }
            finalDate = dTrim
            if isMultiDay {
                let edTrim = endDateText.trimmingCharacters(in: .whitespaces)
                guard DateFormatting.date(from: edTrim) != nil, edTrim > dTrim else {
                    errorMessage = "结束日期需晚于开始日期"
                    return
                }
                finalEndDate = edTrim
            }
        }

        var startMin: Int? = nil
        var endMin: Int? = nil
        switch timeMode {
        case .range:
            guard let s = DateFormatting.parseMinute(startText), s < 1440,
                  let e = DateFormatting.parseMinute(endText), e >= 0, e <= 1440, e != s else {
                errorMessage = "请检查起止时间（如 09:00 – 10:00 或 23:00 – 01:00）"
                return
            }
            startMin = s
            endMin = e
        case .point:
            guard let s = DateFormatting.parseMinute(startText), s < 1440 else {
                errorMessage = "请检查时间点（如 16:30）"
                return
            }
            startMin = s
            endMin = nil
        case .none:
            break
        }

        if var updated = existingItem {
            updated.title = trimmed
            updated.notes = notes
            updated.date = finalDate
            updated.endDate = finalEndDate
            updated.startMinute = startMin
            updated.endMinute = endMin
            updated.colorKey = colorKey
            updated.isImportant = isImportant
            updated.isUrgent = isUrgent
            updated.recurrence = recurrence
            updated.kind = (startMin != nil) ? .event : .task
            state.updateItem(updated)
        } else {
            state.addFullItem(
                title: trimmed,
                notes: notes,
                date: finalDate,
                endDate: finalEndDate,
                startMinute: startMin,
                endMinute: endMin,
                colorKey: colorKey,
                isImportant: isImportant,
                isUrgent: isUrgent,
                recurrence: recurrence
            )
        }
        dismiss()
    }
}
