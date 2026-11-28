# ElegantClipbar

[English](README_EN.md) | 中文

macOS 菜单栏剪贴板工具。界面参照 ClashBar，外观跟随系统明暗模式，数据只保存在本机，除检查更新外不联网。使用 Swift、SwiftUI 和少量 AppKit，无第三方依赖；支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac。

## 使用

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

Release 提供 Apple Silicon + Intel 通用包，均附 SHA-256 校验文件：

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

[MIT License](LICENSE)
