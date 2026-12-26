# Dayring（环计划）

极简、离线优先、零第三方依赖的原生 macOS 24 小时圆环日程工具（Swift + SwiftUI + AppKit + Metal + SQLite WAL）。

> **免费非商业开源声明**：本项目采用 **PolyForm Noncommercial 1.0.0** 协议发布，允许任何人免费使用、学习与个人改装；**严禁用于倒卖、收费分发或其他商业用途**。

![Dayring 3D 昼夜地球模式](docs/screenshots/earth-mode.png)

---

## 界面预览

| 24h 双环作息视图 | 未来七日时间表 |
| :---: | :---: |
| ![24h 双环作息视图](docs/screenshots/clock-mode.png) | ![未来七日时间表](docs/screenshots/seven-day.png) |

| 单纸十字轴四象限 |
| :---: |
| ![单纸十字轴四象限](docs/screenshots/quadrant.png) |

---

## 核心特性

- **24 小时双环时间视图**：内环承载默认作息与 4 套可保存切换的作息方案，外环渲染当日时间段与时间点日程；支持直接拖拽端点、跨零点日程，以及点击锁定色块高亮并展开描述。
- **3D 实时昼夜地球模式（`E`）**：基于 Metal 着色器的实时晨昏交界线与星空视角，搭载零延迟临界阻尼物理惯性光影联动，支持按系统时区自动离线定位、内置 31 个城市、手动填经纬度、按需系统定位，以及鼠标中键任意位置实时扫动光影。
- **未来七日时间表**：吸顶 7 天表头 + 全天任务条，下方 `00:00–24:00` 时间轴支持**拖拽折叠早晚非活跃时段**，时间段与时间点分型展示、重叠自动分栏。
- **建筑感四象限 & 首页四角浮层（`T`）**：单一纸面十字轴线四象限，支持单击象限名直接重命名、跨象限拖拽、悬停快建气泡与自然语言日期识别（如「明天下午三点开会」「28年1月12日」「2pm」）。
- **月历与纪念日年度点阵**：支持公历/农历与闰月纪念日映射到月历，纪念日页融合 365 天无底色点阵进度图与自动追踪最近置顶卡片。
- **桌面小组件 & 全局随手记 & CLI**：单色液态玻璃桌面悬浮小组件、`Control + Space` 全局随手记、系统本地自动提醒，以及配套 `dayring` 命令行工具（与主应用通过 SQLite WAL 实时同步）。

---

## 下载与安装（macOS 14+ · Universal 通用版）

同时兼容 **Apple Silicon（M1–M4）** 与 **Intel Mac**。

1. 前往 [GitHub Releases](https://github.com/Kingsley-Xie/Dayring/releases/latest) 下载 **`Dayring-v1.0.0-macOS-Universal.dmg`**（或 `.zip`）。
2. 打开 `.dmg`，将 `Dayring.app` 拖入「应用程序（`Applications`）」。
3. **首次打开若提示「已损坏，无法打开」**：
   由于本项目免费发布且未购买苹果年度公证证书（Gatekeeper 拦截未公证应用时的默认提示，软件本身完全正常），请在终端执行以下一行命令解除隔离标签，之后即可正常双击启动：

   ```sh
   xattr -cr /Applications/Dayring.app
   ```

---

## 快捷键速查

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘1–4` | 切换今日 / 月历 / 四象限 / 纪念日 |
| `Tab` | 首页圆环下收起 / 展开右侧日程卡片 |
| `E` | 切换 3D 昼夜地球模式 |
| `T` | 首页显示 / 隐藏四角四象限 |
| `Space` | 切换时间 / 倒计时视图 |
| `Control + Space` | 全局呼出随手记 |
| `← / →` | 首页切换前一天 / 后一天 |
| `Esc` | 取消日程选中 / 关闭四角浮层 |
| `中键拖动` | 地球模式下任意位置实时扫动晨昏光影 |
| `⌘N` / `⌘Z` | 新建日程（全页面通用）/ 撤销操作 |

---

## 命令行（CLI）示例

安装后可在应用包内找到 `dayring`（`/Applications/Dayring.app/Contents/MacOS/dayring`），建议软链到 `/usr/local/bin/dayring`：

```sh
dayring add --title "评审会" --start 17:00 --end 18:00 --color emerald --json
```

CLI 写入 SQLite WAL 后，运行中的 Dayring 主界面会自动实时刷新。

---

## 本地构建与打包

环境要求：macOS 14+ 与 Swift 6 / Command Line Tools（或 Xcode 16+）。

```sh
# 运行单元测试
swift test

# 构建 Universal (arm64 + x86_64) 应用包至 build/Dayring.app
./scripts/bundle.sh

# 一键生成 Release 发布包 (.dmg + .zip + SHA256SUMS.txt)
./scripts/release.sh
```

> 说明：源码仓库不包含 Pixabay 授权的原始音频文件（已写入 `.gitignore`）；直接从源码构建时，Dayring 会自动启用内置纯代码合成音效兜底，开箱可编译运行。

---

## 数据与隐私

- 100% 本地离线，无账号、无云同步、无遥测上报。
- 数据库位于：`~/Library/Application Support/Dayring/dayring.sqlite`（支持在「设置 → 数据与 CLI」一键打开目录或备份；从旧版 Dayline 升级时自动无损迁移现有数据）。
- 位置权限仅在用户手动点击「设置 → 使用当前位置」时按需请求，坐标仅保存在本地。

---

## 协议与致谢

- 代码协议：**[PolyForm Noncommercial License 1.0.0](LICENSE)**（允许非商业学习、使用与改装；禁止商业倒卖与收费分发）。
- 第三方素材说明详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
