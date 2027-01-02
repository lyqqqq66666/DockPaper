<div align="center">
  <img src="docs/public/cover.webp" width="100%" alt="DockPaper · 让你的 Mac，拥有自己的风格。蓝紫桌面上的橘猫唱片机与积雪程序坞" />
  <p><strong>DockPaper 是一款 macOS 菜单栏工具，让你自由搭配程序坞装饰、动态壁纸、桌面播放器和桌面伙伴。</strong></p>
  <p>
    <a href="https://github.com/lyqqqq66666/DockPaper/releases/latest"><strong>下载最新版</strong></a>　·　<a href="#themes">主题画廊</a>　·　<a href="#install">安装指南</a>　·　<a href="CHANGELOG.md">更新日志</a>
  </p>
  <sub>macOS 26.0+　 ·　 Apple Silicon 与 Intel 通用版　 ·　 Swift 6　 ·　 MIT</sub>
</div>

## 给程序坞添一点风景

开启 macOS 程序坞的放大效果后，把鼠标从左往右移过应用图标。积雪会在放大的图标和应用名称周围让开，橘猫也会起身走到一旁。移开鼠标，雪沿就会恢复。

<img src="docs/public/dock.webp" width="100%" alt="鼠标从左向右滑过，应用图标依次放大并显示名称，积雪局部退开，橘猫走到右侧，鼠标移开后雪沿恢复" />

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/public/companions.webp" width="100%" alt="戴粉色帽子的橘猫和雪精灵在程序坞上互扔雪球" />
      <br><strong>选一位桌面伙伴</strong><br>
      橘猫、柴犬和白兔任选一位。点「试试互动」，看看今天谁来陪它玩。
    </td>
    <td width="50%" valign="top">
      <img src="docs/public/vinyl.webp" width="100%" alt="动态壁纸中的橘猫眨眼、摇尾巴，黑胶唱片随播放旋转" />
      <br><strong>让壁纸跟着音乐动起来</strong><br>
      连接 Apple Music 后，在桌面唱片机上查看封面、切歌或点击进度条跳转。
    </td>
  </tr>
</table>

## 从菜单栏到管理中心

点菜单栏的爪印，随手调节雪量、暖灯和风向。点右上角的四宫格，打开管理窗口，挑选壁纸、布置小镇或调整伙伴。两处设置实时同步。

<img src="docs/public/studio.webp" width="100%" alt="左侧为管理中心总览，可预览屏保和动态壁纸，右侧为菜单栏快捷面板" />

<a id="themes"></a>
## 主题画廊

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/public/theme-first-snow.webp" width="100%" alt="初雪主题，雾蓝色光带衬托着橘猫和唱片机" />
      <br><strong>初雪</strong> · 动态壁纸与配套屏保<br>
      雾蓝色桌面，可搭配「初雪橘猫」屏保。屏保需单独安装并在系统设置中选择。
    </td>
    <td width="50%" valign="top">
      <img src="docs/public/theme-violet.webp" width="100%" alt="蓝紫主题，紫色光晕与深蓝渐变背景" />
      <br><strong>蓝紫</strong> · 动态壁纸<br>
      把桌面换成蓝紫色光晕，保留当前屏保。桌面播放器可以单独调整位置与大小。
    </td>
  </tr>
</table>

<sub>以上画面基于应用素材和离屏渲染制作。程序坞图标、放大效果、名称气泡、曲目信息和界面状态为演示示例。</sub>

程序坞装饰支持点击穿透，不改写系统 Dock 偏好。动态壁纸默认关闭，开启后覆盖主显示器的桌面背景。要更换系统墙纸，需在「锁屏与屏保」中另行确认。

<details>
<summary>查看手势、装饰、屏保与节能机制</summary>

- **程序坞物理积雪与悬停局部融雪避让**
  - 多层景深雪花随风向飘落并在程序坞顶沿自然堆积，带柔和前檐阴影与底边薄雪纹。
  - **鼠标选应用零遮挡**：指针靠近程序坞时自动触发 60Hz 追踪与局部融雪留白，清晰露出放大图标、应用名称气泡、通知角标与运行圆点，远端雪景连续不闪烁。
  - 支持滑动扫雪、摇一摇抖雪、画圈螺旋飞雪与指针扰雪，所有手势均可独立开关。
- **3 位常驻主角 + 4 位轮流来访伙伴**
  - 常驻主角可选 **草莓熊橘猫**、**围巾柴犬**、**小白兔** 或 **不使用主角**。
  - **雪人、小鸟、企鹅、雪精灵** 按设定频率轮流造访：橘猫与雪精灵双向打雪仗，柴犬/白兔接抛雪球，雪人击掌传球，企鹅推球互动，支持一键「试试互动」即时预览。
- **4 档自适应冬日小镇装饰**
  - 提供松树、彩灯、礼物、木屋（带炊烟）、路灯、围栏、雪橇、底边薄雪 8 项独立开关。
  - 根据程序坞左右留白自动在 **顶沿 / 紧凑 / 标准 / 宽景** 四档间平滑切换；空间不足时自动收起装饰但完整保留你的勾选偏好。
- **「初雪」主题联动：动态桌面壁纸 + Apple 音乐 + 配套屏保**
  - **动态桌面层**：默认关闭，开启后仅覆盖主显示器桌面背景（不篡改你的系统原墙纸设置），提供 **初雪 · 雾蓝** 与 **蓝紫** 两套配色，可单独开关壁纸动画。
  - **Apple 音乐联动**：通过本机 Apple Events 同步当前曲目、专辑封面与播放进度，有曲目时可直接点按桌面唱片机切歌、暂停或跳转进度。
  - **「初雪橘猫」屏保（`SnowKitten.saver`）**：安装到用户目录时使用中文文件名 `初雪橘猫.saver`，支持更新和本次会话撤回，目标为用户屏保目录（`~/Library/Screen Savers`），在管理窗口内**悬停或点击即可原地静音循环预览**，并只读检测系统选中的屏保。不同桌面或显示器的记录不一致时显示「待确认」。
- **原生液态玻璃菜单栏面板 + 1060 × 720 管理中心**
  - 左键点击菜单栏 `🐾` 打开 `324 pt` 液态玻璃快捷面板；点右上角四宫格打开单例可缩放的原生管理窗口。
  - 内置 **跟随系统 / 浅色 / 深色** 三档外观切换，快捷面板与管理窗口共享同一状态源，双向实时同步。
- **严苛节能、发热控制与零系统侵入**
  - **零侵入**：绝不写入 `com.apple.dock` 系统偏好，绝不重启 `Dock` 进程，绝不调用私有锁屏 API；**完全离线、零联网请求、零遥测采集**。
  - **智能停表与降帧**：睡眠、熄屏、会话切离、系统低电量模式、全屏应用或程序坞隐藏时自动暂停渲染与音乐轮询；接入 `ProcessInfo.thermalState`，机身偏热时自动临时降帧保护电池与无风扇机型。

</details>

<a id="install"></a>
## 📦 下载与安装

**从 v0.5.0 升级** 请先退出旧版再替换应用。打开「锁屏与屏保」，按提示更新屏保并核对系统选择。

### 方式一：直接下载 DMG 安装包（推荐）

适用系统：**macOS 26.0 (Tahoe) 及以上**（Universal 通用二进制同时包含 `arm64` 与 `x86_64`）。

1. 前往 [Releases](https://github.com/lyqqqq66666/DockPaper/releases/latest) 下载 `DockPaper-0.6.0-universal.dmg` 及 `SHA256SUMS.txt`。
2. 双击打开 `.dmg` 磁盘映像，将 **`DockPaper.app`** 拖入右侧 **`Applications`（应用程序）** 文件夹并打开。

> **首次打开安全提示说明（开源项目暂未申请 Apple Developer ID 付费公证）：**
> - 若系统提示“无法验证开发者”，请前往 **系统设置 → 隐私与安全性**，滑到底部点击 **「仍要打开」**（不建议关闭系统全局 Gatekeeper）。
> - 如需在终端核对安装包完整性与签名，可执行：
>   ```bash
>   shasum -a 256 -c SHA256SUMS.txt
>   codesign --verify --deep --strict /Applications/DockPaper.app
>   ```

### 方式二：让 AI 助手帮你下载校验安装

如果你使用 Codex、Antigravity 或 Claude Code，可直接复制下面这段安全提示词交给它执行：

> 请帮我从 GitHub 仓库 `lyqqqq66666/DockPaper` 的最新 Release 安装 DockPaper：先检查我的 macOS 版本与芯片架构，下载最新的 universal `.dmg` 安装包与 `SHA256SUMS.txt`，校验 SHA-256，挂载 DMG 后对 `DockPaper.app` 执行 `codesign --verify --deep --strict` 校验，确认无误后复制到 `/Applications` 并卸载 DMG；不要修改我的系统墙纸、程序坞偏好、屏保或关闭全局 Gatekeeper，如遇拦截请提示我到「系统设置 → 隐私与安全性」手动允许。

<details>
<summary>方式三 · 从源码编译构建</summary>

需要先安装支持 Swift 6 的 Xcode 或 Apple 官方命令行工具（`xcode-select --install`）：

```bash
# 1. 运行全量 8 组离屏与几何回归检查
./test.sh

# 2. 编译本机架构版本（默认 arm64，自动在本地目录完成严格签名）
./build.sh

# 或编译双架构通用版并直接生成 Release DMG 安装包（输出在 build/）
./build.sh --universal --dmg

# 3. 启动应用（若旧版正在运行，请先从右上角菜单栏退出旧版）
open DockPaper.app
```

> 注：若仓库位于「文稿 / 桌面 / iCloud 云盘」目录下，`build.sh` 会自动把真实签名产物放在 `~/Library/Developer/DockPaper/Builds/` 并在仓库根目录生成 `DockPaper.app` 软链接，避免云盘写入的 `FinderInfo` 扩展属性破坏 `codesign --strict` 校验。

</details>

## ⚠️ 测试与兼容说明

测试设备为 **MacBook Pro 14"（Apple M5 Pro）**。最低部署版本保持 macOS 26.0。

| 维度 | 当前状态 |
| --- | --- |
| **已真机验证** | Apple Silicon（M 系列芯片）· **macOS 26.6** |
| **适配屏幕** | MacBook Air 13" / 13.6" / 15" 与 MacBook Pro 13" / 14" / 16"（兼顾顶部刘海、ProMotion 帧率封顶与小屏窗口自适应收紧） |
| **Intel (`x86_64`)** | `./build.sh --universal` 已支持构建 `arm64 + x86_64` 双架构通用二进制并通过严格签名校验；**Intel 实机发热与耗电表现待社区/真机补测** |
| **macOS 15–25** | 代码已保留 `NSVisualEffectView` 等 `#available(macOS 26.0, *)` 磨砂降级路径，待独立环境实测后再评估下调最低系统版本 |
| **macOS 27** | 27.3.1（Apple M5 Pro）已检查应用启动、程序坞定位、管理窗口和屏保选择读取。屏保插件已在独立窗口中验证播放，系统全屏、锁屏和多显示器仍待实测。 |

## 在系统墙纸上使用桌面播放器

以下操作适用于当前源码构建，已发布的 v0.6.0 尚未包含独立播放器。

1. 点击爪印 →「壁纸与音乐」。关闭「动态壁纸」，开启「桌面播放器」。也可以同时打开两项。两组动画可以分别关闭。
2. 点击「调整位置与大小」。在主显示器上拖动播放器，拖动四角或用触控板双指缩放。靠近中央或边缘时自动吸附，按住 Option 暂停吸附。
3. 点「完成」或按 Return 保存并锁定。点「恢复默认」可预览默认布局。取消、按 Esc、编辑窗口失去焦点或切换显示器时，放弃未保存的调整。
4. 锁定后，只有已连接且有曲目时的进度条和播放控制区接收点击。拖动其他区域不会移动播放器。管理中心「壁纸与播放器」与快捷面板同步，主题配对在管理中心设置。

首次升级保留原有显示状态。系统墙纸、Apple 音乐连接、桌面伙伴、程序坞装饰和屏保选择保持原样。M 芯片已验证编译与签名，Intel 真机发热/耗电待补测。

## 🕹️ 使用与权限说明

运行后屏幕右上角菜单栏会出现常驻爪印图标 **`🐾`**（若安装了 Ice / Bartender 等菜单栏折叠工具，展开折叠区即可看到，按住 `⌘` 可拖到常驻区）：

- **左键点击 `🐾`**：打开液态玻璃快捷面板，调节雪量、暖灯、风向，触发抖雪/旋风，或进入伙伴、装饰、互动与壁纸子页。
- **点击面板右上角四宫格 `⊞`（或右键菜单「打开管理窗口…」）**：打开管理中心，查看桌面与屏保双预览（支持悬停/点击原地播放）、切换浅色/深色外观、查看供电与热状态。
- **暂停与恢复**。右键菜单栏图标，选择「暂停所有动态效果」可暂时隐藏程序坞装饰、桌面伙伴、桌面播放器和动态壁纸层，停止音乐轮询。Apple Music 继续播放，系统屏保不受影响。「恢复所有动态效果」保留原有开关和程序坞定时暂停的剩余时间。
- **退出时的行为**。在「通用」选择保留当前墙纸和屏保（默认）、恢复原墙纸或每次询问。适用于快捷面板退出、右键退出和窗口内的 ⌘Q。关闭管理窗口不退出应用。右键「恢复系统外观…」可恢复已备份的原墙纸并退出，或恢复后暂停动态效果。更换系统屏保需在系统设置中完成。
- **系统墙纸与锁屏**。在「锁屏与屏保」对照原图和「初雪橘猫」。系统墙纸同步默认关闭，确认后将主显示器当前桌面的单张 JPG 或 PNG 备份到本机并应用同款静帧。默认退出应用后系统墙纸仍保留，重新打开可一键恢复。系统默认航拍墙纸可在确认后备份静态图，恢复动态效果需在系统设置中重新选择。其他无法验证的来源仅供预览。锁屏显示由 macOS 决定，配对主题、应用静帧和选择屏保相互独立。
- **启动时间**。屏保需早于自动息屏。若系统没有返回启动时间，可手动选择系统设置中的分钟数进行对照，不改动系统计时。
- **启用「初雪橘猫」屏幕保护程序**：
  1. 在管理窗口 **「锁屏与屏保」** 点击 **「安装到用户屏保目录」**；
  2. 点击 **「打开系统设置」**，按路径前往 **`系统设置 → 墙纸 → 屏幕保护程序 → 自定义 → 其他 → 初雪橘猫`** 选中；
  3. 能可靠读取选择时显示 **「系统已选」**。更新旧版后请重新核对选择。系统列表的封面和名称由 macOS 决定。
- **可选系统权限（按需授予，不授权也可正常使用核心功能）**：
  - **辅助功能（可选）**：仅用于读取程序坞精确实时边界（显示为「自动」）；未授予时自动退回屏幕可用区与图标数智能「估算」模式，并支持手动微调。
  - **自动化控制 Music（可选）**：仅在开启「连接 Apple 音乐」时请求，用于读取曲目封面与控制播放；未连接或音乐未运行时零轮询。

## 开发与测试

<details>
<summary>查看回归检查与项目结构</summary>

### 🧪 回归检查

`./test.sh` 会在隔离临时目录以 `Swift 6` + `-warnings-as-errors` 编译并执行 8 组自动化检查（不会修改你的真实屏保目录、系统设置或触发音乐授权弹窗）：

1. `OverlayChecks` — 生命周期优先级、睡眠/低电量/全屏/隐藏暂停与恢复
2. `PanelChecks` — 播放器开关组合、编辑确认与取消、浅色/深色/矮屏约束（`324 pt` 宽度与圆角玻璃图层不变量）
3. `SnowSceneChecks` — SpriteKit 离屏像素采样、悬停局部融雪透明区与独立手势开关
4. `TheaterChecks` — 角色漫步状态机、同侧礼貌避让与伙伴互动冷却
5. `ThemeAndSaverChecks` — `paper.*` 偏好无损迁移、主题配对/回滚、macOS 26 屏保状态解析、供电策略、6 种 MacBook 屏幕窗口钳制与 `AppIcon.icns` 校验
6. `WallpaperChecks` — 透明背景、独立动画、偏好迁移、WebKit 双配色渲染、无缝循环帧校验、多分辨率布局与 AppleScript 编译检查
7. `WinterSettingsChecks` — 配置持久化迁移、内置美术资源完整性与四档村庄独立布局
8. `WinterSnowTests` — 积雪高度图、上限钳制、横扫与融雪物理几何

`./test.sh` 还会用合成样本检查能耗预算判定。修改动画、渲染或后台任务后，请按[能耗验收指南](docs/public/energy.md)在同一台 Mac 上分别运行新旧版本的渲染探针。离屏检查不能代替真机能耗对比。

---

### 📁 目录结构

```text
.
├── AGENTS.md                        # AI 代理与协作者统一开发约束规范
├── CONTRIBUTING.md                  # 版本开发、审查与固定回归 SOP
├── Sources/
│   ├── main.swift                   # 应用入口
│   ├── AppDelegate.swift            # 菜单栏图标、液态玻璃悬浮面板与全局生命周期
│   ├── AppConfig.swift              # 三层状态模型（用户意图 / 环境事实 / 有效运行状态）与外观模式
│   ├── DockLocator.swift            # 程序坞边界自动定位（AX）与免权限估算回退
│   ├── DockOverlayWindow.swift      # 点击穿透覆盖层、60Hz 悬停追踪与热状态自适应帧率
│   ├── DockOverlayScene.swift       # SpriteKit 飘雪、局部融雪、底边薄雪与剧场渲染
│   ├── DockTheaterController.swift  # 主角状态机、轮流访客与双向打雪仗编排
│   ├── WinterVillage.swift          # 四档自适应冬日装饰布局引擎
│   ├── WinterSettings.swift         # 伙伴、装饰与手势持久化模型
│   ├── SnowPhysics.swift            # 雪花粒子、积雪高度图与风向物理
│   ├── GroundSnow.swift             # 积雪边缘轮廓与前檐路径生成
│   ├── ControlPanelView.swift       # 324pt 菜单栏快捷控制卡
│   ├── PanelControls.swift          # 玻璃胶囊开关、滑杆、磁贴与触感按钮组件库
│   ├── PanelCollections.swift       # 主角、伙伴与装饰选择器视图
│   ├── PanelSettings.swift          # 互动手势与更多设置页
│   ├── StudioWindowController.swift # 1060×720 单例可缩放管理窗口控制器
│   ├── StudioView.swift             # 9 栏管理中心界面与悬停原地预览卡片
│   ├── InlineVideoPreview.swift     # 原地静音循环 AVQueuePlayer 视频预览组件
│   ├── Wallpaper.swift              # 主屏动态壁纸层、Apple 音乐桥接与动态轮询
│   ├── ThemeCatalog.swift           # 稳定主题 ID、配对同步模式与 paper.* 偏好迁移
│   ├── ScreenSaverManager.swift     # SnowKitten.saver 事务安装、回滚与 macOS 26 实时状态监听
│   └── PowerMonitor.swift           # 供电来源（AC/电池）与热状态（thermalState）监测
├── Saver/                           # 「初雪橘猫」(SnowKitten.saver) 屏保插件源码、缩略图与本地化
├── Wallpaper/                       # 桌面动态壁纸 HTML5 Canvas 渲染器与分层美术资源
├── assets/                          # 应用图标 AppIcon.icns 与 2.5D 角色/小镇精灵图资源
├── Tests/                           # 8 组 Swift 6 自动化回归测试套件
├── Tools/render_lock.py             # 屏保循环视频离线导出脚本
├── docs/public/                     # README 封面、动图与主题预览
├── build.sh                         # 本地签名构建与 --universal 双架构打包脚本
├── test.sh                          # 自动化测试执行脚本
└── LICENSE                          # MIT 开源许可证
```

</details>

## 📜 开源协议与致谢

- 本项目采用 [MIT License](LICENSE) 开源。
- 桌面与程序坞落雪交互参考了优秀的开源项目 [SnowTale](https://github.com/zeyu-snowtale/SnowTale)。
- 菜单栏交互体验灵感参考自 Ice 与 frost。
