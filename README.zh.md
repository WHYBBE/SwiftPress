<p align="center">
  <img src="docs/logo.png" width="128" height="128" alt="SwiftPress">
</p>

<p align="center">
  <a href="https://www.swift.org/"><img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift"></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-15%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+"></a>
  <a href="https://github.com/whynbnb/SwiftPress/blob/main/LICENSE"><img src="https://img.shields.io/github/license/whynbnb/SwiftPress?style=flat-square" alt="License"></a>
  <a href="https://github.com/whynbnb/SwiftPress/commits/main"><img src="https://img.shields.io/github/last-commit/whynbnb/SwiftPress?style=flat-square" alt="Last commit"></a>
</p>

# SwiftPress

> 由 Vibe Coding 而成（DeepSeek V4.1 Flash / OpenCode）

一个简易的 macOS DMG 安装包制作工具，使用 SwiftUI 构建。

![中文预览](docs/preview-cn.png)

## 功能

### 制作 DMG
- 拖入（或浏览选择）`.app` 文件即可制作 DMG 安装包
- 已有选中应用时，拖入新的 `.app` 即可替换；拖放区域保持较大，并在悬停时高亮
- 自动在 DMG 中创建 `/Applications` 替身
- 自动读取 `Info.plist` 中的应用版本号，包含在 DMG 文件名中
- 自动检测应用主可执行文件的架构（Intel / Apple Silicon / Universal）
- 可一键刷新已选应用：重新读取版本/架构，并刷新输出路径
- 可选的文件名架构文字修饰，标签可配置：Intel `x64` / `amd64`（默认）/ `intel`，Apple Silicon `aarch64`（默认）/ `arm64` / `applesilicon`，Universal `universal`（默认）/ `intel+applesilicon` / 空（不添加）
- 架构检测与文字修饰默认开启，可在设置中分别关闭；每次制作也可以选择是否写入文件名
- 可配置文件名分隔符：连字符 `-`（默认）、空格或下划线 `_`
- 可在主界面分别关闭文件名中的版本号和日期；两者默认开启，并会记住开关状态
- 主界面的「自定义文件名」总开关统一管理版本/日期、Mac 词缀和架构选项；关闭后仅使用应用名
- 可选的 Mac 平台词缀：在主界面开启开关，并在设置中选择 `mac`、`macOS` 或 `darwin`（如 `MyApp-v2.1.0-macOS-amd64-20260615.dmg`）
- 在输出文件名中加入打包日期（如 `MyApp-v2.1.0-amd64-20260615.dmg`）
- DMG 卷标名与文件名保持一致
- 可设置打开 DMG 时的图标大小：小 64 / 中 96 / 大 128 / 超大 160，也可自定义或选择「不设置」沿用系统默认；设置会被记住
- 可设置打开 DMG 时的窗口大小：小 480×320 / 中 640×400 / 大 800×500 / 超大 1000×620，也可自定义或选择「不设置」沿用系统默认；设置会被记住
- 干净的安装器布局：自动隐藏工具栏、侧栏、路径栏和状态栏，并自动摆放 app 与 Applications 图标
- 制作在后台线程执行，过程中可随时取消

> 布局直接写入镜像，打包时不会弹出 Finder 窗口，也无需自动化权限。

### 监听目录
- 可添加多个监听目录，每个目录可单独启用/停用
- 每个目录可配置监听内容（扩展名，默认 `.app`）
- 每个目录可配置扫描深度：不扫描子目录 / 只扫描一层 / 递归所有
- 基于 FSEvents 实时更新：新文件立即出现，删除也会同步反映
- 仍在拷贝中的项目会自动延迟复查，避免过早标记为无效；确认无效的项目提供单项重新扫描按钮
- 新发现的文件带 `NEW` 标记；点击即可选为待制作对象
- 大目录在后台扫描并逐步显示结果

### 外观与语言
- 语言切换（跟随系统 / 中文 / English）
- 外观切换（跟随系统 / 浅色 / 深色）
- 设置项自动持久化保存

## 命令行

```bash
# 默认输出名（与 app 同目录，版本号 + 日期）
SwiftPress --app /path/MyApp.app

# 指定输出路径
SwiftPress --app /path/MyApp.app --output /path/MyApp.dmg
SwiftPress --app=/path/MyApp.app -o /path/MyApp.dmg

# 帮助
SwiftPress --help
```

参数：

- `--app <path>` — 待打包的 `.app`（必填）
- `--output, -o <path>` — 输出 DMG 路径（可选）
- `-h, --help` — 显示帮助

命令行会沿用主界面「高级设置」中保存的图标大小、窗口大小、版本/日期开关、Mac 词缀，以及设置中的架构检测、文字修饰与分隔符选项。

未指定 `--output` 时，DMG 默认写在 app 同目录；目录不可写时回退到下载目录；同名文件会按当前分隔符追加序号（默认连字符时为 `-2`、`-3`…）。

## 实现原理

DMG 的布局是直接写进镜像的，打包过程中不调用 Finder。

- App 内置一份预生成的 `.DS_Store` 模板：隐藏工具栏、侧栏、路径栏和状态栏，使用图标视图，并按名称排列图标。
- 打包时把模板复制到 staging 目录，并按设置原地修改字节：
  - **窗口大小** — 替换 `bwsp` 记录中的 `WindowBounds` 字符串，使用等长的空格补位；`WindowBounds` 使用左下角原点，因此会按屏幕高度换算成距顶部 120pt 的位置。
  - **图标大小** — 替换 `icvp` 记录中的 `iconSize` 数值。
- 最后由 `hdiutil create -srcfolder … -format UDZO` 生成 DMG。
- 选择「不设置」时，该项交给 Finder 决定：窗口项会把 `WindowBounds` 键改名，让 Finder 使用默认窗口尺寸；图标大小则回落到 Finder 默认值（48）。

因为 `.DS_Store` 在 `hdiutil` 执行前就已写好，整个打包过程不挂载镜像，也不会弹出 Finder 窗口或请求自动化权限。

架构检测直接读取 `Contents/MacOS/<CFBundleExecutable>` 的 thin 或 universal Mach-O 头部，不调用 `lipo`，也不会启动目标应用。`x86_64` 视为 Intel，`arm64` 视为 Apple Silicon，两者都存在则视为 Universal。只有在架构检测和文字修饰都开启时，配置的标签才会写入文件名。

## 系统要求

- macOS 15.0+
- Xcode 16.0+（Swift 6）

## 构建

### Xcode

打开 `SwiftPress.xcodeproj` 构建运行。

### SPM

```bash
swift build
swift run
```

## 开源协议

MIT

---

[English README](README.md)
