# AGENTS.md — DockPaper 开发与协作规范

本文件为所有参与 `DockPaper` 仓库的 AI 代理（Codex、Antigravity 等）与人类协作者提供统一约束。

## 1. 项目定位
- **产品形态**：原生 macOS 菜单栏轻量工具 App（`LSUIElement = true`，无多余 Dock 图标）+ 配套标准屏保插件（`SnowKitten.saver`）。
- **技术栈**：Swift 6、AppKit、SwiftUI、SpriteKit、WebKit、AVFoundation、ScreenSaver、ServiceManagement、ApplicationServices、CoreGraphics。无 Electron、无第三方依赖包。

## 2. 保护区文件（未经明确授权禁止修改或覆盖）
- `Wallpaper/`（`index.html`、`cat.png`、`foreleg.png`、`lids.png`、`mist.png`）
- `Tools/render_lock.py`
- `Wallpapers/`（本地迭代产物，已 gitignore）
- `Saver/Kitten.swift`、`Saver/Info.plist`（仅在修复经确认的兼容性或版本问题时修改）
- 用户本机的「太浩湖白天」系统墙纸、`com.apple.dock` 偏好、TCC 辅助功能数据库、`~/Library/Screen Savers/`（除非用户主动触发安装/撤回）

## 3. UI 与架构一致性
- **快捷面板约束**：菜单栏弹出面板保持 `ControlCardMetrics.panelWidth = 324 pt`、连续圆角 `30 pt`、`hasShadow = false`、`isOpaque = false`、无边框透明背景；必须通过 `Tests/PanelChecks.swift` 的浅色、深色与矮屏高度约束（`300...640`）。
- **视觉原语复用**：所有新增面板与管理窗口视图必须复用现有 `CardPalette`、`PanelSurface`、`GlassCapsuleSwitch`、`GlassCapsuleSlider`、`PanelAction`、`PanelTile`、`PanelArt`、`PanelDivider`、`TactilePressButtonStyle`；严禁另起一套不协调的视觉主题。
- **玻璃降级**：`NSGlassEffectView` 与 `.glassEffect(...)` 必须保留 `#available(macOS 26.0, *)` 保护与 `NSVisualEffectView` / `PanelSurface` 磨砂回退。
- **三层状态模型**：严格区分「用户意图（持久化）」「环境事实（瞬态）」「有效运行状态（派生）」。管理窗口与快捷面板共享同一份状态源（`AppConfig.shared`、`PaperModel.shared`、`ThemeStore.shared`、`ScreenSaverManager.shared`），双向实时同步。
- **未实现能力诚实标注**：不得把未实现或无法可靠确认的状态展示为“已生效”或可用开关。

## 4. 零系统侵入与安全边界
- 桌面/程序坞覆盖层保持 `ignoresMouseEvents = true`（仅在有曲目时允许桌面播放器按钮区响应点击）。
- 绝不修改 `com.apple.dock` 偏好，绝不 kill / 重启系统 `Dock` 进程。
- 绝不调用私有 API（例如 `SACLockScreenImmediate`）；「播放演示」「启动屏保」「立即锁屏」必须严格分离，锁屏交给 macOS 系统完成或提供 `⌃⌘Q` 指引。
- 屏保状态机必须诚实区分：`未安装 / 版本过旧 / 待系统选择 / 无法确认 / 已确认 / 失败`；无法可靠读取系统选定状态时显示「待确认」，不得凭应用偏好伪装“已确认”。
- 修改主题配对、安装失败或用户取消时，必须保留原有音乐、程序坞装饰、伙伴与位置偏好，并支持撤回/回滚。

## 5. 支持机型、架构、系统与性能规范
- **适配机型**：MacBook Air 13" / 13.6" / 15" 与 MacBook Pro 13" / 14" / 16"（兼顾小屏宽度/高度 clamping、刘海 `safeAreaInsets.top`、ProMotion 120Hz 封顶、无风扇 Air 发热控制）。
- **系统版本基线**：
  - **已真机验证**：`macOS 26.6`（Apple M5 Pro / `Mac17,9`）。
  - **当前发布目标**：`macOS 26.0+`。
  - **macOS 15.0（Sequoia）兼容**：保留现有 `#available` 降级，待独立环境实测后再考虑公开下调最低版本。
  - **macOS 27（Golden Gate）**：二期在升级或具备 27 环境后再做专属适配与验收（注：macOS 27 已停止支持 Intel Mac）。
- **Intel (`x86_64`) 支持**：`build.sh --universal` 可构建 `arm64 + x86_64` 双架构通用二进制（覆盖 macOS 15–26 的 Intel Mac）；文档中必须如实标注“M 芯片已验证编译与签名，Intel 真机发热/耗电待补测”。
- **性能与耗电底线**：
  - 睡眠、屏灭、会话切离、系统低电量模式、全屏遮挡、程序坞隐藏、窗口完全遮挡时必须停止渲染与音乐轮询。
  - 接入 `ProcessInfo.thermalState`：`.serious` / `.critical` 时自动临时降帧或暂停桌面动画，不覆盖用户持久化偏好。
  - 读取 AC/电池供电状态并在性能页真实展示。
  - 音乐 Apple Events 按状态动态降频：未连接或未运行 → 0 次；暂停 → 放宽轮询；播放且可见 → 2s。

## 6. 开源卫生与验证要求
- 不得提交 `DockPaper-需求文档-PRD.md`、`docs/`（除 `docs/public/`）、`Wallpapers/`、个人路径、实机截图、日志或打包产物（`.app` / `.dmg` / `.zip`）。
- 每次代码修改后必须运行并报告：
  1. `./test.sh`
  2. `./build.sh`
  3. `codesign --verify --deep --strict DockPaper.app`
- 跨架构发布前补充：`./build.sh --universal` 与 `lipo -info` 校验。
- 严格区分「离屏测试通过」「编译通过」与「真机已验收」；未经用户同意不得擅自锁屏、修改密码策略、覆盖系统墙纸或向远端发布公开 Release。
