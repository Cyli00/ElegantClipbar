<p align="center">
  <img src="docs/images/hero-zh.webp" alt="ElegantClipbar：优雅的 macOS 菜单栏剪贴板">
</p>

<p align="center">
  <a href="https://github.com/Cyli00/ElegantClipbar/releases/latest"><img src="https://img.shields.io/github/v/release/Cyli00/ElegantClipbar?style=flat-square&color=6366f1" alt="Release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1e1b4b?style=flat-square&logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-6-ec4899?style=flat-square&logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-a855f7?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <a href="README_EN.md">English</a> | 中文
</p>

<p align="center">
  <b>复制过的东西，⌥⌘V 一下就回来。</b><br>
  住在菜单栏里的原生剪贴板历史：轻量、安静、只存在你的 Mac 上。
</p>

<p align="center">
  <a href="https://github.com/Cyli00/ElegantClipbar/releases/latest"><b>⬇︎ 下载最新版本</b></a>
</p>

## 亮点

- ⌨️ **随叫随到**：**⌥⌘V** 或点击菜单栏图标唤醒；↑↓ 选择，回车直接粘贴回原应用，⌥ 回车粘贴纯文本。
- 🗂 **什么都能记**：文本、链接、HTML/RTF 富文本、图片和文件；图片在列表中直接显示缩略图。
- 🔍 **快速找回**：全文与文件路径搜索，忽略大小写和变音符号；常用内容一键置顶，永不被清理。
- 🔒 **隐私优先**：历史只保存在本机，除检查更新外不联网；密码管理器标记为隐藏或临时的内容自动跳过，还可排除指定应用。
- 🎨 **原生质感**：Swift + SwiftUI，无第三方依赖；明暗模式、语言和强调色都跟随系统。
- 💻 **通用安装包**：支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac，DMG 与免安装 ZIP 任选。

<p align="center">
  <img src="docs/images/features-zh.webp" alt="跟随系统明暗、搜索、预览和设置界面">
</p>

## 使用

界面参照 ClashBar：面板挂在菜单栏图标下方，历史、预览和设置共用一个面板，不占 Dock。

- 按 **⌥⌘V** 或点击菜单栏图标打开历史。菜单栏图标填充表示正在记录，空心表示已暂停，可在面板中切换。
- 支持文本、链接、HTML/RTF 富文本、图片和文件，可搜索、预览和置顶；图片在列表中直接显示缩略图。
- 点击记录或按回车，面板关闭并粘贴到原应用；⌥ 回车粘贴纯文本。自动粘贴需要「辅助功能」权限：未授权时点击会先复制内容并自动弹出授权请求，授权后面板会提示可直接粘贴。更新版本后若设置中已开启却无法粘贴，请在「系统设置 → 隐私与安全性 → 辅助功能」中移除 ElegantClipbar 后重新添加。
- 文件只保存路径，原文件移动或删除后记录会提示不可用。
- 内容和格式完全相同才去重并移到最前；文字相同、格式不同的记录分别保留。
- 普通历史默认最多 **1,000 条、30 天**，超过任一限制即清理；置顶记录不清理。

设置：开机启动、唤醒快捷键、历史保留、排除应用、本地备份导入导出、「记录成功」「执行粘贴」两个音效开关（默认关闭，可试听），以及更新。

更新默认每 7 天自动检查一次（可改为每天、每 30 天或关闭），也可随时手动检查；检查只读取 GitHub 上公开的 Release 信息。发现新版本后可一键安装：下载 portable ZIP，校验 SHA-256、bundle ID、版本号和签名，替换当前 app 并自动重启。app 位于只读位置（如直接在 DMG 中运行）时改为打开下载页。更新后需按上文重新授权辅助功能。

原生版从空历史开始，只能导入原生版备份。翻译、WebDAV 同步、自定义主题、分组、独立收藏和工具栏定制不在范围内；旧版实现见 Git 历史。

## 安装

[Release](https://github.com/Cyli00/ElegantClipbar/releases/latest) 提供 Apple Silicon + Intel 通用包，均附 SHA-256 校验文件：

- **DMG**：将 `ElegantClipbar.app` 拖入「应用程序」。
- **Portable ZIP**：解压后直接运行。

两种方式的历史都保存在 `~/Library/Application Support/ElegantClipbar`。当前为 ad-hoc 签名，未经 Apple 公证。

## 构建

需要 Swift 6.0 及以上的 Xcode 或 Command Line Tools。

| 命令 | 作用 | 输出 |
| --- | --- | --- |
| `make check` | 编译 | |
| `make test` | 运行 Swift Testing 测试 | |
| `make build` | 本机架构 release 应用 | `build/ElegantClipbar.app` |
| `make universal` | 通用应用 | `build/universal/ElegantClipbar.app` |
| `make release` | 通用 DMG、portable ZIP 和校验文件 | `build/release/` |
| `make run` | 构建并打开 debug 应用 | `build/ElegantClipbar.app` |

版本号取自 `Resources/Info.plist`，可用 `APP_VERSION=x.y.z BUILD_NUMBER=n` 覆盖。重复打包时，旧产物会移到系统临时目录并输出路径。

推送与 `Info.plist` 版本一致的 `vX.Y.Z` 标签会触发 `Build macOS release`：测试、打包、校验签名并发布 GitHub Release。

想先看看效果而不碰现有历史，可以运行 `build/ElegantClipbar.app/Contents/MacOS/ElegantClipbar --demo`（加 `--demo-dark` 强制暗色）：使用独立的临时数据目录，不记录剪贴板，也不会自动检查或安装更新。

[MIT License](LICENSE)
