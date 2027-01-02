# AGENTS.md — DockPaper 开发与协作规范

本文件为所有参与 `DockPaper` 仓库的 AI 代理（Codex、Antigravity 等）与人类协作者提供统一约束。

## 1. 项目定位
- **产品形态**：原生 macOS 菜单栏轻量工具 App（`LSUIElement = true`，无多余 Dock 图标）+ 配套标准屏保插件（`SnowKitten.saver`）。
- **技术栈**：Swift 6、AppKit、SwiftUI、SpriteKit、WebKit、AVFoundation、ScreenSaver、ServiceManagement、ApplicationServices、CoreGraphics。无 Electron。仅允许应用内自动更新使用固定版本的 Sparkle 2，屏保与其他模块不引入第三方依赖。更新检查默认关闭，下载后须经用户确认才可安装，普通退出不得触发更新。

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

### 5.1 系统与架构

正式最低部署版本为 **macOS 26.0**，App 与内置屏保保持一致。开发机、SDK 的版本和产品最低版本分别记录。未经确认不得改变发布基线。

| 系统 | 目标架构 | 开发与验收要求 |
| --- | --- | --- |
| macOS 27.x | arm64 | 主开发环境。27.3.1、M5 Pro（Mac17,9）已验证启动、部分播放器窗口交互和插电渲染探针。其余小版本按实际测试记录。 |
| macOS 26.x | arm64、x86_64 | 正式兼容基线。26.6 有历史真机记录，独立播放器等新功能需单独回归。Intel 仅限可运行 26 的机型。 |
| macOS 15.x | arm64、x86_64 | 实验性编译目标，保留旧系统回退。当前独立透明播放器及位置编辑依赖 macOS 26。补齐或明确功能限制并完成独立环境实测后，再评估下调最低版本。 |
| macOS 14 及更早 | 暂无 | 当前不承诺支持。 |

- 新增系统 API 时检查引入版本，使用 `#available`、`@available` 隔离，保留可用的旧路径。缺少等价能力时禁用相关入口并说明原因，保留用户偏好。升级、降级和撤回均需检查旧设置。
- App 与屏保共用架构支持策略。避免仅适用于某个芯片的依赖。按系统能力、可用屏幕区域、像素、热状态和供电调整行为，避免硬编码芯片白名单。
- macOS 27 无 Intel 真机目标。交叉编译和 Rosetta 运行均不能代替 Intel 真机验收。文档中如实标注“M 芯片已验证编译与签名，Intel 真机发热/耗电待补测”。

### 5.2 设备回归与性能

- **笔记本**：保留 MacBook Air 13" / 13.6" / 15"、MacBook Pro 13" / 14" / 16" 的布局覆盖。用早期 M 系列、无风扇 Air 和 MacBook Neo 检查小屏、内存、发热与电池负载。检查刘海 `safeAreaInsets.top` 和 ProMotion 120 Hz 封顶。
- **台式机与外接屏**：iMac 验证高分辨率负载，Mac mini、Mac Studio、Mac Pro 验证不同缩放、多屏切换、主屏变更和休眠恢复。上述机型均为测试目标，实测范围另记。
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
- 新增系统 API、修改部署目标、架构或打包逻辑，以及发布前，按 [兼容性检查](CONTRIBUTING.md#兼容性检查) 运行 `./Tools/check-compatibility.sh`。缺少 SDK、架构或设备时明确标注未验证的范围。
- 跨架构发布前补充 `./build.sh --universal`，对 App 和屏保执行 `lipo -info`，再用 `./Tools/check-compatibility.sh --verify DockPaper.app` 核对待发布产物。
- 严格区分「离屏测试通过」「编译通过」与「真机已验收」；未经用户同意不得擅自锁屏、修改密码策略、覆盖系统墙纸或向远端发布公开 Release。

## 7. 能耗预算与分级验收

### 7.1 开发前
- 在变更说明中列出新增工作（绘制面积、帧率、粒子与缓存上限、计时器和跨进程调用）、触发条件、暂停条件、恢复方式和验证场景。按实际执行路径分级，静态素材也可能改变渲染行为。
- 优先复用场景和调度器。静态装饰只在内容或布局变化时更新，布局稳定后不得阻止场景停帧。动态效果只更新变化区域，缓存需有大小上限和失效条件；引入独立计时器时说明原因、频率、去重和销毁路径。
- 实际刷新取决于效果是否可见且正在变化。例如没有彩灯的松树、亮度或节奏为零的灯不能保活，木屋烟雾独立判断。隐藏、禁用及第 5 节暂停条件生效时，停止相关动画和轮询。恢复时不得重复启动任务。
- 根据实际供电、热状态、显示像素和交互需要临时调整负载，不按屏幕刷新率无条件绘制，不写回用户偏好。保留原有画面、动作时序和交互区域。

### 7.2 验收层级
1. 所有代码修改执行第 6 节的测试、构建、签名验证。新增行为同时补充可重复的自动化检查。只改文案或复用现有绘制路径的静态换肤按需实测。
2. 改变动画、渲染、可见性、计时器、后台任务或唤醒行为，必须做同机同场景的修改前后对比。运行 `Tools/energy.sh` 覆盖标准渲染场景，工具未覆盖的路径补充专项测试。壁纸改动同时检查分层画面、暂停恢复、屏保关键帧与循环接缝。不要为测试覆盖素材或触发系统锁屏。
3. 发布前复测默认组合、全开、单项开关、交互、遮挡、恢复、插电和电池。覆盖 Air、Pro、Intel 和外接屏，缺设备时注明待测，不得把模拟结果当成真机验收。M 芯片已验证编译与签名，Intel 真机发热/耗电待补测。

### 7.3 判定
- 单项预算检查功能关闭时相对旧版的持续增量、开启时相对同版关闭的增量、关闭后是否回到基准波动范围。未启用功能不得新增持续任务。组合总预算独立检查默认及全开，包含主进程和关联 WebKit 进程。
- 基准与复测方法见 [能耗验收](docs/public/energy.md)。记录版本、机型、系统、分辨率、供电、预热、采样时长、重复次数、中位数和波动范围。CPU、唤醒和活动监视器评分均不能直接换算成续航。
- 确定性行为失败必须修复。量化指标超限时排除干扰并复测，确认超标则不得通过。预算调整需独立说明依据和审查，禁止用新结果自动覆盖上限。缺少可信样本的场景记录为待测，不填零或标记通过。
