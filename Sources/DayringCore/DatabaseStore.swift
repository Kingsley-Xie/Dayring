import Foundation
import SQLite3

public enum DatabaseError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "无法打开数据库: \(msg)"
        case .prepareFailed(let msg): return "SQL 准备失败: \(msg)"
        case .stepFailed(let msg): return "SQL 执行失败: \(msg)"
        case .notFound(let msg): return "未找到记录: \(msg)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class DatabaseStore {
    public let path: String
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()

    public static func defaultDatabasePath() -> String {
        if let env = ProcessInfo.processInfo.environment["DAYRING_DB_PATH"], !env.isEmpty {
            return env
        }
        if let legacyEnv = ProcessInfo.processInfo.environment["DAYLINE_DB_PATH"], !legacyEnv.isEmpty {
            return legacyEnv
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let targetDir = appSupport.appendingPathComponent("Dayring", isDirectory: true)
        let targetDB = targetDir.appendingPathComponent("dayring.sqlite")
        let legacyDir = appSupport.appendingPathComponent("Dayline", isDirectory: true)
        let legacyDB = legacyDir.appendingPathComponent("dayline.sqlite")
        migrateLegacyDatabaseIfNeeded(from: legacyDB, to: targetDB)
        return targetDB.path
    }

    private static func migrateLegacyDatabaseIfNeeded(from legacyDB: URL, to targetDB: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetDB.path), fm.fileExists(atPath: legacyDB.path) else { return }
        let targetDir = targetDB.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: legacyDB.path + suffix)
                let dst = URL(fileURLWithPath: targetDB.path + suffix)
                if fm.fileExists(atPath: src.path) && !fm.fileExists(atPath: dst.path) {
                    try fm.copyItem(at: src, to: dst)
                }
            }
        } catch {
            // Best-effort copy; keep legacy directory intact as backup.
        }
    }

    public init(path: String = DatabaseStore.defaultDatabasePath()) throws {
        self.path = path
        let dirURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let handle { sqlite3_close(handle) }
            throw DatabaseError.openFailed(msg)
        }
        self.db = opened

        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA busy_timeout=3000;")
        try execute("PRAGMA foreign_keys=ON;")
        try migrate()
        checkpointWAL()
    }

    public func checkpointWAL() {
        try? execute("PRAGMA wal_checkpoint(TRUNCATE);")
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func migrate() throws {
        try withTransaction {
            try execute("""
                CREATE TABLE IF NOT EXISTS meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
            """)
            try execute("""
                CREATE TABLE IF NOT EXISTS routine_blocks (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    start_minute INTEGER NOT NULL,
                    end_minute INTEGER NOT NULL,
                    color_key TEXT NOT NULL,
                    icon TEXT NOT NULL,
                    sort_order INTEGER NOT NULL DEFAULT 0
                );
            """)
            try execute("""
                CREATE TABLE IF NOT EXISTS items (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    date TEXT,
                    end_date TEXT,
                    start_minute INTEGER,
                    end_minute INTEGER,
                    is_all_day INTEGER NOT NULL DEFAULT 0,
                    is_completed INTEGER NOT NULL DEFAULT 0,
                    is_important INTEGER NOT NULL DEFAULT 0,
                    is_urgent INTEGER NOT NULL DEFAULT 0,
                    color_key TEXT NOT NULL DEFAULT 'terracotta',
                    icon TEXT NOT NULL DEFAULT 'calendar',
                    kind TEXT NOT NULL DEFAULT 'task',
                    recurrence TEXT NOT NULL DEFAULT 'none',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
            """)
            try execute("""
                CREATE TABLE IF NOT EXISTS anniversaries (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    calendar_kind TEXT NOT NULL DEFAULT 'solar',
                    mode TEXT NOT NULL DEFAULT 'countdown',
                    year INTEGER NOT NULL,
                    month INTEGER NOT NULL,
                    day INTEGER NOT NULL,
                    is_leap_month INTEGER NOT NULL DEFAULT 0,
                    repeats_yearly INTEGER NOT NULL DEFAULT 0,
                    color_key TEXT NOT NULL DEFAULT 'terracotta',
                    is_pinned INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
            """)
            if !columnExists(table: "items", column: "end_date") {
                try execute("ALTER TABLE items ADD COLUMN end_date TEXT;")
            }
            if !columnExists(table: "items", column: "recurrence") {
                try execute("ALTER TABLE items ADD COLUMN recurrence TEXT NOT NULL DEFAULT 'none';")
            }
            try execute("CREATE INDEX IF NOT EXISTS idx_items_date ON items(date);")
            try execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('schema_version', '4');")
            try execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('change_seq', '0');")
        }
    }

    public func getMeta(key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        var stmt: OpaquePointer?
        let sql = "SELECT value FROM meta WHERE key = ?;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        if sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) {
            return String(cString: ptr)
        }
        return nil
    }

    public func setMeta(key: String, value: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            let sql = """
                INSERT INTO meta (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw DatabaseError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, key)
            bindText(stmt, 2, value)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.stepFailed(lastError())
            }
            try bumpChangeSeqLocked()
        }
    }

    public func currentChangeSeq() -> Int {
        getMeta(key: "change_seq").flatMap(Int.init) ?? 0
    }

    private func bumpChangeSeqLocked() throws {
        try execute("""
            INSERT INTO meta (key, value) VALUES ('change_seq', '1')
            ON CONFLICT(key) DO UPDATE SET value = CAST(CAST(value AS INTEGER) + 1 AS TEXT);
        """)
    }

    public static func defaultRoutineTemplates() -> [RoutineBlock] {
        [
            RoutineBlock(title: "睡眠", startMinute: 0, endMinute: 480, colorKey: "sleep", icon: "moon.stars", sortOrder: 0),
            RoutineBlock(title: "晨间整理", startMinute: 480, endMinute: 570, colorKey: "morning", icon: "sunrise", sortOrder: 1),
            RoutineBlock(title: "上午专注", startMinute: 570, endMinute: 720, colorKey: "focus", icon: "laptopcomputer", sortOrder: 2),
            RoutineBlock(title: "午休充电", startMinute: 720, endMinute: 840, colorKey: "rest", icon: "cup.and.saucer", sortOrder: 3),
            RoutineBlock(title: "下午推进", startMinute: 840, endMinute: 1110, colorKey: "work", icon: "square.grid.2x2", sortOrder: 4),
            RoutineBlock(title: "晚间复盘", startMinute: 1110, endMinute: 1350, colorKey: "evening", icon: "book.closed", sortOrder: 5),
            RoutineBlock(title: "睡前放松", startMinute: 1350, endMinute: 1440, colorKey: "night", icon: "moon", sortOrder: 6)
        ]
    }

    public func seedDefaultsIfEmpty(today: String = DateFormatting.dateString(from: Date())) throws {
        lock.lock()
        defer { lock.unlock() }
        let routineCount = try countRows(table: "routine_blocks")
        let itemCount = try countRows(table: "items")
        guard routineCount == 0 && itemCount == 0 else { return }

        try withTransaction {
            for block in Self.defaultRoutineTemplates() {
                try insertRoutineLocked(block)
            }
            let now = Date()
            let sampleItems: [TaskItem] = [
                TaskItem(
                    title: "深度专注时段",
                    notes: "按 E 切换 3D 昼夜地球模式，中键拖动可实时扫动光影",
                    date: today,
                    startMinute: 600,
                    endMinute: 690,
                    isImportant: true,
                    isUrgent: true,
                    colorKey: "terracotta",
                    icon: "sparkles",
                    kind: .event,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "午间休息与散步",
                    notes: "按 Tab 收起右侧日程卡片，沉浸浏览 24h 圆环",
                    date: today,
                    startMinute: 750,
                    endMinute: 810,
                    colorKey: "emerald",
                    icon: "cup.and.saucer",
                    kind: .event,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "项目推进与复盘",
                    notes: "按 T 呼出四角四象限，支持跨象限拖拽分类",
                    date: today,
                    startMinute: 870,
                    endMinute: 960,
                    isImportant: true,
                    colorKey: "cobalt",
                    icon: "slider.horizontal.3",
                    kind: .event,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "傍晚提醒示例",
                    notes: "时间点示例（圆环外圈显示为圆点）",
                    date: today,
                    startMinute: 990,
                    endMinute: nil,
                    isImportant: true,
                    colorKey: "berry",
                    icon: "bell",
                    kind: .event,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "运动与拉伸",
                    notes: "保持晚上 30–60 分钟轻量训练节奏",
                    date: today,
                    startMinute: 1170,
                    endMinute: 1260,
                    colorKey: "amber",
                    icon: "figure.run",
                    kind: .event,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "欢迎使用 Dayring",
                    date: today,
                    isCompleted: true,
                    colorKey: "emerald",
                    icon: "checkmark.circle",
                    kind: .task,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "按 Control + Space 呼出全局随手记",
                    date: today,
                    isImportant: true,
                    colorKey: "cobalt",
                    icon: "bolt",
                    kind: .task,
                    createdAt: now,
                    updatedAt: now
                ),
                TaskItem(
                    title: "试试输入「明天下午三点开会」自动识别时间",
                    date: today,
                    colorKey: "terracotta",
                    icon: "list.bullet",
                    kind: .task,
                    createdAt: now,
                    updatedAt: now
                )
            ]
            for item in sampleItems {
                try insertItemLocked(item)
            }
            try bumpChangeSeqLocked()
        }
    }

    public func fetchRoutineBlocks() throws -> [RoutineBlock] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT id, title, start_minute, end_minute, color_key, icon, sort_order
            FROM routine_blocks
            ORDER BY start_minute ASC, sort_order ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        var blocks: [RoutineBlock] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = UUID(uuidString: columnText(stmt, 0)) ?? UUID()
            let title = columnText(stmt, 1)
            let start = Int(sqlite3_column_int(stmt, 2))
            let end = Int(sqlite3_column_int(stmt, 3))
            let colorKey = columnText(stmt, 4)
            let icon = columnText(stmt, 5)
            let order = Int(sqlite3_column_int(stmt, 6))
            blocks.append(RoutineBlock(id: id, title: title, startMinute: start, endMinute: end, colorKey: colorKey, icon: icon, sortOrder: order))
        }
        return blocks
    }

    public func replaceRoutineBlocks(_ blocks: [RoutineBlock]) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            try execute("DELETE FROM routine_blocks;")
            for (index, var block) in blocks.enumerated() {
                block.sortOrder = index
                try insertRoutineLocked(block)
            }
            try bumpChangeSeqLocked()
        }
    }

    public func fetchItems(forDate date: String) throws -> [TaskItem] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT id, title, notes, date, end_date, start_minute, end_minute, is_all_day, is_completed,
                   is_important, is_urgent, color_key, icon, kind, created_at, updated_at, recurrence
            FROM items
            WHERE date = ? OR (date IS NOT NULL AND end_date IS NOT NULL AND date <= ? AND end_date >= ?)
            ORDER BY COALESCE(start_minute, 9999) ASC, created_at ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, date)
        bindText(stmt, 2, date)
        bindText(stmt, 3, date)
        return collectItems(stmt)
    }

    public func fetchAllItems() throws -> [TaskItem] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT id, title, notes, date, end_date, start_minute, end_minute, is_all_day, is_completed,
                   is_important, is_urgent, color_key, icon, kind, created_at, updated_at, recurrence
            FROM items
            ORDER BY COALESCE(date, '9999-99-99') ASC, COALESCE(start_minute, 9999) ASC, created_at ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        return collectItems(stmt)
    }

    public func addItem(_ item: TaskItem) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            try insertItemLocked(item)
            try bumpChangeSeqLocked()
        }
    }

    public func updateItem(_ item: TaskItem) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            let sql = """
                UPDATE items
                SET title = ?, notes = ?, date = ?, end_date = ?, start_minute = ?, end_minute = ?,
                    is_all_day = ?, is_completed = ?, is_important = ?, is_urgent = ?,
                    color_key = ?, icon = ?, kind = ?, recurrence = ?, updated_at = ?
                WHERE id = ?;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw DatabaseError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, item.title)
            bindText(stmt, 2, item.notes)
            bindOptionalText(stmt, 3, item.date)
            bindOptionalText(stmt, 4, item.endDate)
            bindOptionalInt(stmt, 5, item.startMinute)
            bindOptionalInt(stmt, 6, item.endMinute)
            sqlite3_bind_int(stmt, 7, item.isAllDay ? 1 : 0)
            sqlite3_bind_int(stmt, 8, item.isCompleted ? 1 : 0)
            sqlite3_bind_int(stmt, 9, item.isImportant ? 1 : 0)
            sqlite3_bind_int(stmt, 10, item.isUrgent ? 1 : 0)
            bindText(stmt, 11, item.colorKey)
            bindText(stmt, 12, item.icon)
            bindText(stmt, 13, item.kind.rawValue)
            bindText(stmt, 14, item.recurrence.rawValue)
            sqlite3_bind_double(stmt, 15, Date().timeIntervalSince1970)
            bindText(stmt, 16, item.id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.stepFailed(lastError())
            }
            try bumpChangeSeqLocked()
        }
    }

    @discardableResult
    public func toggleCompleted(id: UUID) throws -> TaskItem {
        lock.lock()
        defer { lock.unlock() }
        let items = try fetchAllItems()
        guard var item = items.first(where: { $0.id == id }) else {
            throw DatabaseError.notFound(id.uuidString)
        }
        item.isCompleted.toggle()
        item.updatedAt = Date()
        try updateItem(item)
        return item
    }

    @discardableResult
    public func resolveItem(idOrPrefix: String) throws -> TaskItem {
        let lower = idOrPrefix.lowercased()
        let items = try fetchAllItems()
        if let exact = items.first(where: { $0.id.uuidString.lowercased() == lower }) {
            return exact
        }
        let matches = items.filter { $0.id.uuidString.lowercased().hasPrefix(lower) }
        if matches.count == 1 {
            return matches[0]
        }
        if matches.count > 1 {
            throw DatabaseError.notFound("ID 前缀不唯一: \(idOrPrefix)")
        }
        throw DatabaseError.notFound(idOrPrefix)
    }

    public func seedDefaultAnniversariesIfEmpty() throws {
        lock.lock()
        defer { lock.unlock() }
        let count = try countRows(table: "anniversaries")
        guard count == 0 else { return }

        try withTransaction {
            let now = Date()
            let defaults: [AnniversaryItem] = [
                AnniversaryItem(
                    title: "农历新年",
                    notes: "正月初一",
                    calendarKind: .lunar,
                    mode: .countdown,
                    year: 2027,
                    month: 1,
                    day: 1,
                    isLeapMonth: false,
                    repeatsYearly: true,
                    colorKey: "terracotta",
                    isPinned: false,
                    createdAt: now,
                    updatedAt: now
                ),
                AnniversaryItem(
                    title: "元旦",
                    calendarKind: .solar,
                    mode: .countdown,
                    year: 2027,
                    month: 1,
                    day: 1,
                    isLeapMonth: false,
                    repeatsYearly: true,
                    colorKey: "cobalt",
                    isPinned: false,
                    createdAt: now,
                    updatedAt: now
                )
            ]
            for item in defaults {
                try insertAnniversaryLocked(item)
            }
            try bumpChangeSeqLocked()
        }
    }

    public func fetchAnniversaries() throws -> [AnniversaryItem] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT id, title, notes, calendar_kind, mode, year, month, day,
                   is_leap_month, repeats_yearly, color_key, is_pinned, created_at, updated_at
            FROM anniversaries
            ORDER BY is_pinned DESC, created_at ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        var result: [AnniversaryItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = UUID(uuidString: columnText(stmt, 0)) ?? UUID()
            let title = columnText(stmt, 1)
            let notes = columnText(stmt, 2)
            let calKind = AnniversaryCalendarKind(rawValue: columnText(stmt, 3)) ?? .solar
            let mode = AnniversaryMode(rawValue: columnText(stmt, 4)) ?? .countdown
            let year = Int(sqlite3_column_int(stmt, 5))
            let month = Int(sqlite3_column_int(stmt, 6))
            let day = Int(sqlite3_column_int(stmt, 7))
            let isLeap = sqlite3_column_int(stmt, 8) != 0
            let repeats = sqlite3_column_int(stmt, 9) != 0
            let colorKey = columnText(stmt, 10)
            let isPinned = sqlite3_column_int(stmt, 11) != 0
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 12))
            let updatedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 13))
            result.append(AnniversaryItem(
                id: id,
                title: title,
                notes: notes,
                calendarKind: calKind,
                mode: mode,
                year: year,
                month: month,
                day: day,
                isLeapMonth: isLeap,
                repeatsYearly: repeats,
                colorKey: colorKey,
                isPinned: isPinned,
                createdAt: createdAt,
                updatedAt: updatedAt
            ))
        }
        return result
    }

    public func addAnniversary(_ item: AnniversaryItem) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            try insertAnniversaryLocked(item)
            try bumpChangeSeqLocked()
        }
    }

    public func updateAnniversary(_ item: AnniversaryItem) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            let sql = """
                UPDATE anniversaries
                SET title = ?, notes = ?, calendar_kind = ?, mode = ?, year = ?, month = ?, day = ?,
                    is_leap_month = ?, repeats_yearly = ?, color_key = ?, is_pinned = ?, updated_at = ?
                WHERE id = ?;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw DatabaseError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, item.title)
            bindText(stmt, 2, item.notes)
            bindText(stmt, 3, item.calendarKind.rawValue)
            bindText(stmt, 4, item.mode.rawValue)
            sqlite3_bind_int(stmt, 5, Int32(item.year))
            sqlite3_bind_int(stmt, 6, Int32(item.month))
            sqlite3_bind_int(stmt, 7, Int32(item.day))
            sqlite3_bind_int(stmt, 8, item.isLeapMonth ? 1 : 0)
            sqlite3_bind_int(stmt, 9, item.repeatsYearly ? 1 : 0)
            bindText(stmt, 10, item.colorKey)
            sqlite3_bind_int(stmt, 11, item.isPinned ? 1 : 0)
            sqlite3_bind_double(stmt, 12, Date().timeIntervalSince1970)
            bindText(stmt, 13, item.id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.stepFailed(lastError())
            }
            try bumpChangeSeqLocked()
        }
    }

    public func deleteAnniversary(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            let sql = "DELETE FROM anniversaries WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw DatabaseError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.stepFailed(lastError())
            }
            try bumpChangeSeqLocked()
        }
    }

    @discardableResult
    public func resolveAnniversary(idOrPrefix: String) throws -> AnniversaryItem {
        let lower = idOrPrefix.lowercased()
        let items = try fetchAnniversaries()
        if let exact = items.first(where: { $0.id.uuidString.lowercased() == lower }) {
            return exact
        }
        let matches = items.filter { $0.id.uuidString.lowercased().hasPrefix(lower) }
        if matches.count == 1 { return matches[0] }
        if matches.count > 1 { throw DatabaseError.notFound("纪念日 ID 前缀不唯一: \(idOrPrefix)") }
        throw DatabaseError.notFound(idOrPrefix)
    }

    private func insertAnniversaryLocked(_ item: AnniversaryItem) throws {
        let sql = """
            INSERT INTO anniversaries (
                id, title, notes, calendar_kind, mode, year, month, day,
                is_leap_month, repeats_yearly, color_key, is_pinned, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.id.uuidString)
        bindText(stmt, 2, item.title)
        bindText(stmt, 3, item.notes)
        bindText(stmt, 4, item.calendarKind.rawValue)
        bindText(stmt, 5, item.mode.rawValue)
        sqlite3_bind_int(stmt, 6, Int32(item.year))
        sqlite3_bind_int(stmt, 7, Int32(item.month))
        sqlite3_bind_int(stmt, 8, Int32(item.day))
        sqlite3_bind_int(stmt, 9, item.isLeapMonth ? 1 : 0)
        sqlite3_bind_int(stmt, 10, item.repeatsYearly ? 1 : 0)
        bindText(stmt, 11, item.colorKey)
        sqlite3_bind_int(stmt, 12, item.isPinned ? 1 : 0)
        sqlite3_bind_double(stmt, 13, item.createdAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 14, item.updatedAt.timeIntervalSince1970)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.stepFailed(lastError())
        }
    }

    public func deleteItem(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        try withTransaction {
            let sql = "DELETE FROM items WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw DatabaseError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.stepFailed(lastError())
            }
            try bumpChangeSeqLocked()
        }
    }

    // MARK: - Helpers

    private func insertRoutineLocked(_ block: RoutineBlock) throws {
        let sql = """
            INSERT INTO routine_blocks (id, title, start_minute, end_minute, color_key, icon, sort_order)
            VALUES (?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, block.id.uuidString)
        bindText(stmt, 2, block.title)
        sqlite3_bind_int(stmt, 3, Int32(block.startMinute))
        sqlite3_bind_int(stmt, 4, Int32(block.endMinute))
        bindText(stmt, 5, block.colorKey)
        bindText(stmt, 6, block.icon)
        sqlite3_bind_int(stmt, 7, Int32(block.sortOrder))
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.stepFailed(lastError())
        }
    }

    private func insertItemLocked(_ item: TaskItem) throws {
        let sql = """
            INSERT INTO items (
                id, title, notes, date, end_date, start_minute, end_minute, is_all_day, is_completed,
                is_important, is_urgent, color_key, icon, kind, recurrence, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.id.uuidString)
        bindText(stmt, 2, item.title)
        bindText(stmt, 3, item.notes)
        bindOptionalText(stmt, 4, item.date)
        bindOptionalText(stmt, 5, item.endDate)
        bindOptionalInt(stmt, 6, item.startMinute)
        bindOptionalInt(stmt, 7, item.endMinute)
        sqlite3_bind_int(stmt, 8, item.isAllDay ? 1 : 0)
        sqlite3_bind_int(stmt, 9, item.isCompleted ? 1 : 0)
        sqlite3_bind_int(stmt, 10, item.isImportant ? 1 : 0)
        sqlite3_bind_int(stmt, 11, item.isUrgent ? 1 : 0)
        bindText(stmt, 12, item.colorKey)
        bindText(stmt, 13, item.icon)
        bindText(stmt, 14, item.kind.rawValue)
        bindText(stmt, 15, item.recurrence.rawValue)
        sqlite3_bind_double(stmt, 16, item.createdAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 17, item.updatedAt.timeIntervalSince1970)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.stepFailed(lastError())
        }
    }

    private func collectItems(_ stmt: OpaquePointer?) -> [TaskItem] {
        var result: [TaskItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = UUID(uuidString: columnText(stmt, 0)) ?? UUID()
            let title = columnText(stmt, 1)
            let notes = columnText(stmt, 2)
            let date = columnOptionalText(stmt, 3)
            let endDate = columnOptionalText(stmt, 4)
            let startMinute = columnOptionalInt(stmt, 5)
            let endMinute = columnOptionalInt(stmt, 6)
            let isAllDay = sqlite3_column_int(stmt, 7) != 0
            let isCompleted = sqlite3_column_int(stmt, 8) != 0
            let isImportant = sqlite3_column_int(stmt, 9) != 0
            let isUrgent = sqlite3_column_int(stmt, 10) != 0
            let colorKey = columnText(stmt, 11)
            let icon = columnText(stmt, 12)
            let kindRaw = columnText(stmt, 13)
            let kind = ItemKind(rawValue: kindRaw) ?? .task
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14))
            let updatedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 15))
            let recurrenceRaw = columnOptionalText(stmt, 16) ?? "none"
            let recurrence = RecurrenceRule(rawValue: recurrenceRaw) ?? .none
            result.append(TaskItem(
                id: id,
                title: title,
                notes: notes,
                date: date,
                endDate: endDate,
                startMinute: startMinute,
                endMinute: endMinute,
                isAllDay: isAllDay,
                isCompleted: isCompleted,
                isImportant: isImportant,
                isUrgent: isUrgent,
                colorKey: colorKey,
                icon: icon,
                kind: kind,
                recurrence: recurrence,
                createdAt: createdAt,
                updatedAt: updatedAt
            ))
        }
        return result
    }

    private func columnExists(table: String, column: String) -> Bool {
        var stmt: OpaquePointer?
        let sql = "PRAGMA table_info(\(table));"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if columnText(stmt, 1) == column {
                return true
            }
        }
        return false
    }

    private func countRows(table: String) throws -> Int {
        var stmt: OpaquePointer?
        let sql = "SELECT COUNT(*) FROM \(table);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    private func withTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try body()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func execute(_ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? lastError()
            sqlite3_free(errMsg)
            throw DatabaseError.stepFailed(msg)
        }
    }

    private func lastError() -> String {
        guard let db else { return "unknown" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            bindText(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer?, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int(stmt, index, Int32(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func columnOptionalText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return columnText(stmt, index)
    }

    private func columnOptionalInt(_ stmt: OpaquePointer?, _ index: Int32) -> Int? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int(stmt, index))
    }
}
