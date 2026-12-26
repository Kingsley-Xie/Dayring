import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var copied: Bool = false
    @State private var latInput: String = ""
    @State private var lonInput: String = ""
    @State private var coordError: String? = nil

    private static let authorSignatureImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "author_signature", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    private var cliSample: String {
        "dayring add --title \"测试日程\" --start 17:00 --end 18:00 --color emerald --json"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("设置")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .tracking(-0.4)

                settingCard(title: "常规与反馈") {
                    VStack(spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("隐藏已完成事项")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text("全局隐藏今日圆环、列表、月历与四象限中已勾选的项目")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.hideCompletedItems },
                                set: { state.setHideCompletedItems($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }

                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("全局交互音效")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text("控制完成勾选与地球时间跳转等所有应用内音效")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Button {
                                SoundFeedback.playCompletion(forcePreview: true)
                            } label: {
                                Text("试听")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Palette.inkSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Palette.recessed))
                            }
                            .buttonStyle(.plain)

                            Toggle("", isOn: Binding(
                                get: { state.soundEnabled },
                                set: { state.setSoundEnabled($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                }

                settingCard(title: "地球视角与位置") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(state.earthLocationName) · \(EarthCityCatalog.formattedCoordinates(latitude: state.earthLatitude, longitude: state.earthLongitude))")
                                    .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Palette.ink)
                                Text("默认按系统时区离线推算；不自动联网，也不主动索要定位权限")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()

                            Button {
                                state.requestSystemEarthLocation()
                            } label: {
                                HStack(spacing: 5) {
                                    if state.isLocatingEarth {
                                        ProgressView()
                                            .controlSize(.mini)
                                    }
                                    Text(state.isLocatingEarth ? "定位中" : "使用当前位置")
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Palette.darkCard))
                            }
                            .buttonStyle(.plain)
                            .disabled(state.isLocatingEarth)

                            Button("按时区重置") {
                                state.resetEarthLocationToTimeZone()
                                syncCoordInputsFromState()
                                coordError = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Palette.recessed))
                        }

                        if let feedback = state.earthLocationFeedback {
                            Text(feedback)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.sage)
                        }

                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        // Preset city dropdown
                        HStack(spacing: 12) {
                            Text("常用城市")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Palette.inkSecondary)
                            Spacer()
                            Menu {
                                Section("中国") {
                                    ForEach(EarthCityCatalog.chinaPresets) { city in
                                        Button("\(city.name)  \(EarthCityCatalog.formattedCoordinates(latitude: city.latitude, longitude: city.longitude))") {
                                            state.setEarthLocation(name: city.name, latitude: city.latitude, longitude: city.longitude)
                                            syncCoordInputsFromState()
                                            coordError = nil
                                        }
                                    }
                                }
                                Section("全球") {
                                    ForEach(EarthCityCatalog.globalPresets) { city in
                                        Button("\(city.name)  \(EarthCityCatalog.formattedCoordinates(latitude: city.latitude, longitude: city.longitude))") {
                                            state.setEarthLocation(name: city.name, latitude: city.latitude, longitude: city.longitude)
                                            syncCoordInputsFromState()
                                            coordError = nil
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(state.earthLocationName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Palette.ink)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(Palette.inkMuted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5.5)
                                .background(Capsule().fill(Palette.recessed))
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                        }

                        // Manual coordinate inputs
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Text("自定义坐标")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                Spacer()

                                HStack(spacing: 5) {
                                    Text("纬度")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Palette.inkMuted)
                                    TextField("23.13", text: $latInput)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Palette.ink)
                                        .frame(width: 74)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.canvas))
                                        .onSubmit(applyCustomCoordinates)
                                }

                                HStack(spacing: 5) {
                                    Text("经度")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Palette.inkMuted)
                                    TextField("113.26", text: $lonInput)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Palette.ink)
                                        .frame(width: 78)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.canvas))
                                        .onSubmit(applyCustomCoordinates)
                                }

                                Button("应用", action: applyCustomCoordinates)
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5.5)
                                    .background(Capsule().fill(Palette.recessedStrong))
                            }

                            if let coordError {
                                Text(coordError)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.accentWarm)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            } else {
                                Text("北纬 / 东经为正，南纬 / 西经为负；也支持在纬度栏直接粘贴「23.13, 113.26」")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.inkMuted)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }

                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        HStack {
                            Text("在地球表面显示位置光点")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Palette.inkSecondary)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.earthShowBeacon },
                                set: { state.setEarthShowBeacon($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                    .onAppear(perform: syncCoordInputsFromState)
                    .onChange(of: state.earthLatitude) { _, _ in syncCoordInputsFromState() }
                    .onChange(of: state.earthLongitude) { _, _ in syncCoordInputsFromState() }
                }

                settingCard(title: "桌面小组件") {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("液态玻璃迷你色环")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text("单色白灰 · 显示当前事项 · 双击打开主窗口")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.desktopWidgetEnabled },
                                set: { state.setDesktopWidgetEnabled($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }

                        if state.desktopWidgetEnabled {
                            HStack(spacing: 10) {
                                Text("尺寸")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                HStack(spacing: 2) {
                                    ForEach([("small", "小"), ("medium", "中")], id: \.0) { key, label in
                                        let selected = (state.desktopWidgetSize == key)
                                        Button {
                                            withAnimation(Motion.snappy) {
                                                state.setDesktopWidgetSize(key)
                                            }
                                        } label: {
                                            Text(label)
                                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(selected ? Color.white : Color.clear))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2.5)
                                .background(Capsule().fill(Palette.recessed))

                                Spacer()

                                Text("层级")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                HStack(spacing: 2) {
                                    ForEach([(false, "贴合桌面"), (true, "置顶悬浮")], id: \.0) { pinned, label in
                                        let selected = (state.desktopWidgetPinnedTop == pinned)
                                        Button {
                                            withAnimation(Motion.snappy) {
                                                state.setDesktopWidgetPinnedTop(pinned)
                                            }
                                        } label: {
                                            Text(label)
                                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(selected ? Color.white : Color.clear))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2.5)
                                .background(Capsule().fill(Palette.recessed))

                                Button("重置位置") {
                                    state.resetWidgetOrigin()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Palette.recessed))
                            }

                            HStack {
                                Text("显示剩余倒计时")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { state.desktopWidgetShowCountdown },
                                    set: { state.setDesktopWidgetShowCountdown($0) }
                                ))
                                .toggleStyle(.switch)
                                .labelsHidden()
                            }
                        }
                    }
                }

                settingCard(title: "随手记与自启动") {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("全局随手记（Control + Space）")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text(GlobalHotKeyManager.shared.isRegistered
                                     ? "已注册全局热键 · 支持「14:00-15:30 评审 明天 !」"
                                     : "应用内可用（若与系统输入法冲突，可在系统快捷键中调整）")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Button("立即呼出") {
                                QuickCaptureController.shared.show()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Palette.recessed))
                        }

                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("登录时自动启动")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text("开机自动加载桌面小组件与系统提醒")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.launchAtLoginEnabled },
                                set: { state.setLaunchAtLogin($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                }

                settingCard(title: "作息环") {
                    HStack {
                        Text("\(state.routineBlocks.count) 个默认时段 · 直接在圆环上拖拽编辑")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Palette.inkSecondary)
                        Spacer()
                        Button("在圆环上编辑") {
                            withAnimation(Motion.sidebarSpring) {
                                state.selectedTab = .today
                                state.selectedRoutineID = state.routineBlocks.first?.id
                                state.isEditingRoutine = true
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6.5)
                        .background(Capsule().fill(Palette.darkCard))
                    }
                }

                settingCard(title: "系统通知") {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("日程自动提醒")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                let statusSuffix = (state.autoRemindersEnabled && (state.notificationStatus == "已授权" || state.notificationStatus == "临时授权"))
                                    ? " · 已排程 \(state.scheduledReminderCount) 条"
                                    : ""
                                Text(state.notificationStatus + statusSuffix)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.autoRemindersEnabled },
                                set: { state.setAutoRemindersEnabled($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }

                        if state.autoRemindersEnabled {
                            HStack(spacing: 10) {
                                Text("提前提醒")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                Spacer()
                                HStack(spacing: 2) {
                                    ForEach([(0, "准时"), (5, "5分"), (10, "10分"), (15, "15分"), (30, "30分")], id: \.0) { mins, label in
                                        let selected = (state.reminderLeadMinutes == mins)
                                        Button {
                                            withAnimation(Motion.snappy) {
                                                state.setReminderLeadMinutes(mins)
                                            }
                                        } label: {
                                            Text(label)
                                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(selected ? Color.white : Color.clear))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2.5)
                                .background(Capsule().fill(Palette.recessed))
                            }
                        }

                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        HStack(spacing: 12) {
                            if let feedback = state.notificationFeedback {
                                Text(feedback)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.sage)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button("刷新") {
                                state.refreshNotificationStatus()
                                state.syncAutoReminders()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(Palette.recessed))

                            Button("10 秒测试") {
                                state.requestAndTriggerTestNotification()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(Palette.darkCard))
                        }
                    }
                }

                settingCard(title: "数据与 CLI") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(state.dbPath)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Palette.inkSecondary)
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("#\(state.changeSeq)")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.canvas))

                        HStack(spacing: 10) {
                            Text(cliSample)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button(copied ? "已复制" : "复制") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(cliSample, forType: .string)
                                withAnimation(Motion.snappy) { copied = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    withAnimation(Motion.snappy) { copied = false }
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(copied ? Palette.sage : Palette.inkSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.canvas))

                        HStack(spacing: 8) {
                            Spacer()
                            Button("打开数据目录") {
                                state.revealDatabaseInFinder()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Palette.recessed))

                            Button("备份数据库") {
                                state.exportDatabaseBackup()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Palette.darkCard))
                        }
                    }
                }

                settingCard(title: "快捷键速查") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 10) {
                        shortcutRow(key: "⌘1–4", label: "切换今日 / 月历 / 四象限 / 纪念日")
                        shortcutRow(key: "Tab", label: "收起 / 展开首页右侧日程")
                        shortcutRow(key: "E", label: "切换 3D 昼夜地球模式")
                        shortcutRow(key: "T", label: "显示 / 隐藏首页四角四象限")
                        shortcutRow(key: "Space", label: "切换时间 / 倒计时视图")
                        shortcutRow(key: "⌃ Space", label: "呼出全局随手记")
                        shortcutRow(key: "← / →", label: "首页切换前一天 / 后一天")
                        shortcutRow(key: "Esc", label: "取消日程选中 / 关闭四角浮层")
                        shortcutRow(key: "中键拖动", label: "地球模式任意处扫动光影")
                        shortcutRow(key: "⌘N / ⌘Z", label: "新建日程 / 撤销操作")
                    }
                }

                settingCard(title: "关于 Dayring（环计划）") {
                    VStack(alignment: .leading, spacing: 8) {
                        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
                        HStack(spacing: 8) {
                            Text("Dayring v\(ver) · 环计划")
                                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                            Text("Universal · macOS 14+")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Palette.inkMuted)
                            Spacer()
                            Text("零依赖 · 本地离线")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.sage)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Palette.sage.opacity(0.12)))
                        }
                        Text("PolyForm Noncommercial 1.0.0 · 免费开源非商业项目，允许学习与个人改装，禁止商业倒卖。")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.inkSecondary)
                        Text("地球纹理：NASA Earth Observatory (Public Domain)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.inkMuted)
                    }
                }

                // Minimal centered handwritten signature colophon
                VStack(spacing: 8) {
                    Text("Crafted with care.")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .tracking(0.2)

                    if let sig = Self.authorSignatureImage {
                        Image(nsImage: sig)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 36)
                            .foregroundStyle(Palette.ink.opacity(0.68))
                            .padding(.vertical, 2)
                    }

                    Text("© 2026 Kingsley Xie")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(Palette.inkMuted)
                        .tracking(0.2)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
                .padding(.bottom, 10)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 720, alignment: .leading)
            .overlayScrollIndicators()
        }
    }

    private func shortcutRow(key: String, label: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .frame(minWidth: 52)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Palette.canvas)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Palette.hairline, lineWidth: 0.8)
                        )
                )
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private func syncCoordInputsFromState() {
        latInput = String(format: "%.2f", state.earthLatitude)
        lonInput = String(format: "%.2f", state.earthLongitude)
    }

    private func applyCustomCoordinates() {
        guard let parsed = EarthCityCatalog.parseCoordinatePair(latText: latInput, lonText: lonInput) else {
            coordError = "请输入有效坐标：纬度 -80 ~ 80，经度 -180 ~ 180"
            return
        }
        coordError = nil
        let label = EarthCityCatalog.nearestCityName(latitude: parsed.latitude, longitude: parsed.longitude) ?? "自定义坐标"
        state.setEarthLocation(name: label, latitude: parsed.latitude, longitude: parsed.longitude)
        syncCoordInputsFromState()
        state.earthLocationFeedback = "已应用 \(label)（\(EarthCityCatalog.formattedCoordinates(latitude: parsed.latitude, longitude: parsed.longitude))）"
    }

    private func settingCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSheet(cornerRadius: 18)
    }
}
