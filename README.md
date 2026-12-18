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
- **最小权限与双向同步**：支持 macOS 27.3+ 单项辅助功能权限模式——关闭「控制整台 Mac 和所有 App」时，仅对你勾选的应用生效，并在「隐私与安全 → 系统与 App 保护覆盖」增删应用后 2 秒内自动双向同步；已入单项模式后底部「+ 添加应用 ↗」直接一步跳转系统设置，无需重复选择。
- **智能避让控件**：只接管标题栏空白区域，自动避开交通灯按钮、标签页、搜索框、扩展按钮和滚动区；添加 Google Chrome 时同步支持拖动「实时字幕」浮窗。
- **高辨识度矢量顶栏图标与原生毛玻璃面板**：
  - 18pt 四向移窗十字单色矢量 Template 顶栏图标，自动适配深浅壁纸，直观呈现正常 / 暂停 / 待授权三态；
  - 左键呼出原生毛玻璃弹出面板（运行中的应用置顶 + 真实图标 + 单应用独立开关，未打开的应用默认折叠）；
  - 右键顶栏图标快速暂停、打开隐私设置或退出。

## 安装与使用

1. 前往 [Releases](https://github.com/YIFO98/Glider/releases/latest) 下载 `Glider-2.0.1.zip`，解压后将 `Glider.app` 拖入 `/Applications`。
2. 由于开源 Release 包采用 ad-hoc 签名（未经 Apple 公证），首次打开若提示「无法验证开发者 / 已损坏」，可在终端执行一次移除隔离属性：

   ```bash
   xattr -cr /Applications/Glider.app
   ```

3. 启动 **Glider** 后，点击顶部菜单栏的 **四向移窗十字图标**，按你的系统版本完成授权：

   **macOS 27.3+ 单项授权模式（推荐，最小权限一步同步）**

   1. 点 Glider 面板左下角 **「+ 添加应用 ↗」**（或 **「隐私设置」**），自动打开 **系统设置 → 隐私与安全 → 系统与 App 保护覆盖**。
   2. 在应用列表中找到 **Glider.app**，点击它最右侧的 **`ⓘ`（详细信息）** 按钮。
   3. 在弹出的详情窗口左下角点击 **`+`**，选取需要辅助拖动的应用（支持 `/Applications` 内的普通应用，也支持 `~/Applications/Chrome Apps.localized` 中的 Chrome 网页应用）。
   4. **关键一步**：将新添加应用右侧的下拉权限从「先请求许可」改为 **「始终」**（若停留在「先请求许可」，Glider 不会自动同步），然后点右下角 **「完成」**。
   5. 等待约 2 秒，Glider 会自动把该应用同步进守护列表并生效。后续想临时停用某个应用，直接在 Glider 面板关掉对应单应用开关即可；想继续新增其他应用，点 **「+ 添加应用 ↗」** 按第 2–4 步添加一次即可，无需在 Glider 内重复选择。

   **macOS 14.0–27.2 或尚未开启单项授权的首次配置**

   - 点面板左下角 **「+ 添加应用」** 从运行中的应用或 `/Applications` 选取目标应用；若系统未自动弹出授权框，Glider 会于约 0.35 秒后自动跳转至 **系统设置 → 隐私与安全 → 辅助功能**，打开 Glider 开关即可生效。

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
