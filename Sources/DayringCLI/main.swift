import Foundation
import DayringCore

struct CLIResponse<T: Encodable>: Encodable {
    let ok: Bool
    let data: T
}

struct TodayPayload: Encodable {
    let date: String
    let changeSeq: Int
    let routines: [RoutineBlock]
    let items: [TaskItem]
}

struct DeletePayload: Encodable {
    let deletedId: String
    let title: String
}

enum CLIError: Error, LocalizedError {
    case invalidArguments(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments(let msg): return msg
        }
    }
}

private func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(value)
    if let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

private func printHelp() {
    let text = """
    dayring — Dayring（环计划）命令行接口

    用法:
      dayring today [--json]
      dayring list [--date YYYY-MM-DD] [--json]
      dayring routines [--json]
      dayring add --title <标题> [--date YYYY-MM-DD | --undated] [--time HH:MM | --start HH:MM [--end HH:MM]]
                  [--repeat <none|daily|weekdays|weekly|monthly>]
                  [--notes <备注>] [--important] [--urgent] [--color <色板名>] [--icon <SF图标>] [--json]
      dayring done <id或前缀> [--json]
      dayring delete <id或前缀> [--json]
      dayring anniversary list [--json]
      dayring anniversary add --title <标题> --date YYYY-MM-DD [--lunar] [--leap]
                              [--countup] [--yearly] [--pin] [--color <色板名>] [--json]
      dayring anniversary delete <id或前缀> [--json]
      dayring --help

    色板名: terracotta, emerald, cobalt, amber, berry, rose
    环境变量: DAYRING_DB_PATH 可覆盖默认数据库路径（兼容旧变量 DAYLINE_DB_PATH）
    """
    print(text)
}

private func parseFlagValue(_ args: [String], flag: String) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func run() throws {
    var args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first, command != "--help", command != "-h", command != "help" else {
        printHelp()
        return
    }
    args.removeFirst()
    let wantsJSON = args.contains("--json")
    args.removeAll { $0 == "--json" }

    let store = try DatabaseStore()
    let today = DateFormatting.dateString(from: Date())
    try store.seedDefaultsIfEmpty(today: today)

    switch command {
    case "today":
        let routines = try store.fetchRoutineBlocks()
        let items = try store.fetchItems(forDate: today)
        let seq = store.currentChangeSeq()
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: TodayPayload(date: today, changeSeq: seq, routines: routines, items: items)))
        } else {
            print("今日 \(today)  (change_seq=\(seq))")
            for item in items {
                let mark = item.isCompleted ? "[x]" : "[ ]"
                let time = item.timeRangeLabel.map { " \($0)" } ?? ""
                let shortID = String(item.id.uuidString.prefix(8))
                print("  \(mark) \(shortID)\(time)  \(item.title)")
            }
        }

    case "list":
        let targetDate = parseFlagValue(args, flag: "--date")
        let items = try targetDate.map { try store.fetchItems(forDate: $0) } ?? store.fetchAllItems()
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: items))
        } else {
            for item in items {
                let mark = item.isCompleted ? "[x]" : "[ ]"
                let datePart = item.date ?? "无日期"
                let timePart = item.timeRangeLabel ?? "全天/待办"
                print("  \(mark) \(String(item.id.uuidString.prefix(8)))  \(datePart)  \(timePart)  \(item.title)")
            }
        }

    case "routines":
        let routines = try store.fetchRoutineBlocks()
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: routines))
        } else {
            for block in routines {
                print("  \(block.timeRangeLabel)  \(block.title) (\(block.colorKey))")
            }
        }

    case "add":
        guard let title = parseFlagValue(args, flag: "--title")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            throw CLIError.invalidArguments("缺少必填参数 --title")
        }
        let undated = args.contains("--undated")
        if undated && parseFlagValue(args, flag: "--date") != nil {
            throw CLIError.invalidArguments("--date 与 --undated 不能同时使用")
        }
        let date: String? = undated ? nil : (parseFlagValue(args, flag: "--date") ?? today)
        let pointTimeStr = parseFlagValue(args, flag: "--time")
        let startStr = parseFlagValue(args, flag: "--start") ?? pointTimeStr
        let endStr = parseFlagValue(args, flag: "--end")
        var startMin: Int?
        var endMin: Int?
        if let startStr {
            guard let parsed = DateFormatting.parseMinute(startStr), parsed < 1440 else {
                throw CLIError.invalidArguments("无效的时间格式 (期望 HH:MM): \(startStr)")
            }
            startMin = parsed
        }
        if let endStr {
            guard let parsed = DateFormatting.parseMinute(endStr), parsed >= 0, parsed <= 1440 else {
                throw CLIError.invalidArguments("无效的 --end 时间格式 (期望 HH:MM): \(endStr)")
            }
            endMin = parsed
        }
        if startMin == nil && endMin != nil {
            throw CLIError.invalidArguments("指定 --end 时必须同时指定 --start")
        }
        if let s = startMin, let e = endMin, e == s {
            throw CLIError.invalidArguments("结束时间不能与开始时间相同（支持跨零点如 23:00–01:00）")
        }

        let recurrenceRaw = parseFlagValue(args, flag: "--repeat") ?? "none"
        guard let recurrence = RecurrenceRule(rawValue: recurrenceRaw) else {
            throw CLIError.invalidArguments("无效的 --repeat 参数（可选 none/daily/weekdays/weekly/monthly）: \(recurrenceRaw)")
        }

        let notes = parseFlagValue(args, flag: "--notes") ?? ""
        let colorKey = parseFlagValue(args, flag: "--color") ?? (startMin != nil ? "terracotta" : "emerald")
        let icon = parseFlagValue(args, flag: "--icon") ?? (startMin != nil ? "calendar" : "checkmark.circle")
        let isImportant = args.contains("--important")
        let isUrgent = args.contains("--urgent")
        let kind: ItemKind = startMin != nil ? .event : .task

        let item = TaskItem(
            title: title,
            notes: notes,
            date: date,
            startMinute: startMin,
            endMinute: endMin,
            isImportant: isImportant,
            isUrgent: isUrgent,
            colorKey: colorKey,
            icon: icon,
            kind: kind,
            recurrence: recurrence
        )
        try store.addItem(item)
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: item))
        } else {
            print("已添加: \(String(item.id.uuidString.prefix(8)))  \(item.title)")
        }

    case "done":
        guard let target = args.first else {
            throw CLIError.invalidArguments("请指定要完成的任务 ID 或前缀")
        }
        let existing = try store.resolveItem(idOrPrefix: target)
        var updated = existing
        updated.isCompleted = true
        updated.updatedAt = Date()
        try store.updateItem(updated)
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: updated))
        } else {
            print("已完成: \(String(updated.id.uuidString.prefix(8)))  \(updated.title)")
        }

    case "delete":
        guard let target = args.first else {
            throw CLIError.invalidArguments("请指定要删除的任务 ID 或前缀")
        }
        let existing = try store.resolveItem(idOrPrefix: target)
        try store.deleteItem(id: existing.id)
        if wantsJSON {
            try printJSON(CLIResponse(ok: true, data: DeletePayload(deletedId: existing.id.uuidString, title: existing.title)))
        } else {
            print("已删除: \(String(existing.id.uuidString.prefix(8)))  \(existing.title)")
        }

    case "anniversary":
        guard let sub = args.first else {
            throw CLIError.invalidArguments("缺少子命令: list / add / delete")
        }
        args.removeFirst()
        try store.seedDefaultAnniversariesIfEmpty()
        switch sub {
        case "list":
            let list = try store.fetchAnniversaries()
            if wantsJSON {
                try printJSON(CLIResponse(ok: true, data: list))
            } else {
                for item in list {
                    let eval = AnniversaryEngine.evaluate(item)
                    let cal = item.calendarKind == .lunar ? "农历" : "公历"
                    print("  \(String(item.id.uuidString.prefix(8)))  [\(cal)] \(item.title)  \(eval.resolvedGregorianDate)  (\(eval.dayCount)天)")
                }
            }
        case "add":
            guard let title = parseFlagValue(args, flag: "--title")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else {
                throw CLIError.invalidArguments("缺少必填参数 --title")
            }
            guard let dateStr = parseFlagValue(args, flag: "--date") else {
                throw CLIError.invalidArguments("缺少必填参数 --date YYYY-MM-DD")
            }
            let parts = dateStr.split(separator: "-")
            guard parts.count == 3,
                  let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
                  (1...12).contains(m), (1...31).contains(d) else {
                throw CLIError.invalidArguments("无效日期格式 (期望 YYYY-MM-DD): \(dateStr)")
            }
            let item = AnniversaryItem(
                title: title,
                notes: parseFlagValue(args, flag: "--notes") ?? "",
                calendarKind: args.contains("--lunar") ? .lunar : .solar,
                mode: args.contains("--countup") ? .countup : .countdown,
                year: y,
                month: m,
                day: d,
                isLeapMonth: args.contains("--leap"),
                repeatsYearly: args.contains("--yearly"),
                colorKey: parseFlagValue(args, flag: "--color") ?? "terracotta",
                isPinned: args.contains("--pin")
            )
            try store.addAnniversary(item)
            if wantsJSON {
                try printJSON(CLIResponse(ok: true, data: item))
            } else {
                print("已添加纪念日: \(String(item.id.uuidString.prefix(8)))  \(item.title)")
            }
        case "delete":
            guard let target = args.first else {
                throw CLIError.invalidArguments("请指定要删除的纪念日 ID 或前缀")
            }
            let existing = try store.resolveAnniversary(idOrPrefix: target)
            try store.deleteAnniversary(id: existing.id)
            if wantsJSON {
                try printJSON(CLIResponse(ok: true, data: DeletePayload(deletedId: existing.id.uuidString, title: existing.title)))
            } else {
                print("已删除纪念日: \(String(existing.id.uuidString.prefix(8)))  \(existing.title)")
            }
        default:
            throw CLIError.invalidArguments("未知 anniversary 子命令: \(sub)")
        }

    default:
        throw CLIError.invalidArguments("未知命令: \(command)。运行 `dayring --help` 查看帮助。")
    }
}

do {
    try run()
} catch {
    let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    fputs("error: \(msg)\n", stderr)
    exit(1)
}
