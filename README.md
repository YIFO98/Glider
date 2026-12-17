<p align="center">
  <img src="Resources/AppIcon_1024.png" width="128" height="128" alt="Glider App Icon" />
</p>

<h1 align="center">Glider</h1>

<p align="center">
  轻量原生 macOS 菜单栏窗口拖动辅助工具 · Effortless titlebar window dragging for Electron &amp; Chromium apps on macOS.
</p>

<p align="center">
  <a href="https://github.com/YIFO98/Glider/releases/latest">下载最新版 Release</a> ·
  <span>macOS 14.0+ (Apple Silicon)</span> ·
  <span>MIT License</span>
</p>

---

## 为什么做 Glider？

部分 Electron、Chromium 或自定义标题栏的 macOS 应用（如 Spotify、VS Code、网盘客户端、Chrome 网页应用与 Chrome 实时字幕浮窗等），在某些系统环境下常出现「按住标题栏空白处拖不动窗口」的情况。

**Glider** 是一个零第三方依赖、纯 Swift / SwiftUI / AppKit 编写的极简菜单栏小工具：
- **零预设、按需接管**：开箱不预置任何应用清单，完全由你按需添加或通过系统「隐私与安全」单项授权启用。
- **最小权限与双向同步**：支持 macOS 单项辅助功能权限模式——关闭「控制整台 Mac 和所有 App」时，仅对你勾选的应用生效，并在「隐私与安全」增删应用后 2 秒内自动双向同步。
- **智能避让控件**：只接管标题栏空白区域，自动避开交通灯按钮、标签页、搜索框、扩展按钮和滚动区；添加 Google Chrome 时同步支持拖动「实时字幕」浮窗。
- **原生毛玻璃面板与矢量顶栏图标**：
  - 18pt 单色矢量 Template 顶栏图标，自动适配深浅壁纸，直观呈现正常 / 暂停 / 待授权三态；
  - 左键呼出原生毛玻璃弹出面板（运行中的应用置顶 + 真实图标 + 单应用独立开关，未打开的应用默认折叠）；
  - 右键顶栏图标快速暂停、打开隐私设置或退出。

## 安装与使用

1. 前往 [Releases](https://github.com/YIFO98/Glider/releases/latest) 下载 `Glider-2.0.0.zip`，解压后将 `Glider.app` 拖入 `/Applications`。
2. 由于开源 Release 包采用 ad-hoc 签名（未经 Apple 公证），首次打开若提示「无法验证开发者 / 已损坏」，可在终端执行一次移除隔离属性：

   ```bash
   xattr -cr /Applications/Glider.app
   ```

3. 启动 **Glider** 后，点击顶部菜单栏图标，点左下角 **「+ 添加应用」** 选取正在运行的应用或从 `/Applications` 选取，按系统弹窗授予该应用的辅助功能权限即可生效。

## 从源码构建与测试

需要 macOS 14.0+ 及 Xcode Command Line Tools（Apple Silicon）：

```bash
# 运行离线规则单元测试
xcrun swiftc -swift-version 5 Sources/DragRules.swift Tests/main.swift -o /tmp/DragRulesTests
/tmp/DragRulesTests && rm -f /tmp/DragRulesTests

# 构建 Glider.app（默认 ad-hoc 签名；如需本机证书可传 CODESIGN_ID="Apple Development"）
./build.sh
```

只读窗口诊断（不移动任何窗口、不读取窗口标题内容）：

```bash
open -W -n -a ./Glider.app --stdout /tmp/glider_probe.out --args --probe && cat /tmp/glider_probe.out
```

## 隐私说明

- Glider 完全离线运行，无任何网络请求、埋点或遥测。
- 仅查询目标应用窗口的几何位置、层级与无障碍控件角色，不读取屏幕像素、窗口标题文本或任何页面内容。

## License

[MIT](LICENSE)
