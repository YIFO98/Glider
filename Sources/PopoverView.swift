import AppKit
import SwiftUI

struct AppRowItem: Identifiable, Equatable {
    let id: String
    let name: String
    let isRunning: Bool
    let isAllowed: Bool
    let isEnabled: Bool
    let isRecent: Bool
}

final class GliderStore: ObservableObject {
    @Published var version: String = "2.0.0"
    @Published var globalPaused: Bool = false
    @Published var globalAccessWarning: Bool = false
    @Published var statusHeadline: String = "正在同步…"
    @Published var moveCount: Int = 0
    @Published var latestMovedName: String = ""
    @Published var runningApps: [AppRowItem] = []
    @Published var inactiveApps: [AppRowItem] = []
    @Published var availableRunningNormal: [AppCatalog.Entry] = []
    @Published var availableRunningWeb: [AppCatalog.Entry] = []
    @Published var missingAuthCount: Int = 0
    @Published var usesSystemSettingsAddFlow: Bool = false

    var onToggleGlobalPause: ((Bool) -> Void)?
    var onToggleAppEnabled: ((AppRowItem, Bool) -> Void)?
    var onRemoveApp: ((AppRowItem) -> Void)?
    var onAddRunningApp: ((AppCatalog.Entry) -> Void)?
    var onPickApplications: (() -> Void)?
    var onRequestMissingAccess: (() -> Void)?
    var onRequestAppAccess: ((AppRowItem) -> Void)?
    var onOpenPrivacySettings: (() -> Void)?
    var onShowSetupGuide: (() -> Void)?
    var onRevealInFinder: (() -> Void)?
    var onQuit: (() -> Void)?
}

struct GliderPopoverView: View {
    @ObservedObject var store: GliderStore
    @State private var showInactive = false

    private var activeCount: Int {
        (store.runningApps + store.inactiveApps).filter { $0.isAllowed && $0.isEnabled }.count
    }

    private var totalKnownCount: Int {
        store.runningApps.count + store.inactiveApps.count
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

            bannerSection
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Divider()
                .opacity(0.6)

            appListSection

            Divider()
                .opacity(0.6)

            footerSection
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
        .frame(width: 322)
        .background(Color.clear)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Glider")
                        .font(.system(size: 15, weight: .bold))
                    Text(store.version)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Text(store.statusHeadline)
                    .font(.system(size: 11.5))
                    .foregroundStyle(store.globalAccessWarning || store.missingAuthCount > 0 ? Color.orange : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { !store.globalPaused },
                set: { enabled in store.onToggleGlobalPause?(!enabled) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .help(store.globalPaused ? "恢复 Glider 窗口拖动辅助" : "暂停 Glider 窗口拖动辅助")
        }
    }

    // MARK: - Status / Warning Banner

    @ViewBuilder
    private var bannerSection: some View {
        if store.globalAccessWarning {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                Text("全机控制已开：请关闭以恢复一步同步")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("去关闭") { store.onOpenPrivacySettings?() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else if store.missingAuthCount > 0 {
            HStack(spacing: 8) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                Text("有 \(store.missingAuthCount) 款应用待单项授权")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer(minLength: 4)
                Button("立即授权") { store.onRequestMissingAccess?() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.mini)
                    .help("请求系统单项授权；若系统未弹出授权框，将自动跳转至「隐私与安全」")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.globalPaused || totalKnownCount == 0 ? Color.secondary.opacity(0.45) : Color.green)
                        .frame(width: 7, height: 7)
                    Text(bannerLeftText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(store.globalPaused ? .secondary : .primary)
                }
                Spacer()
                if !store.latestMovedName.isEmpty {
                    Text("最近：\(store.latestMovedName)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("隐私双向同步")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Color(nsColor: .controlAccentColor).opacity(store.globalPaused ? 0.05 : 0.09),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        }
    }

    private var bannerLeftText: String {
        if store.globalPaused { return "已暂停接管" }
        if totalKnownCount == 0 { return "尚未添加应用" }
        if store.moveCount == 0 { return "静默守护中 · \(activeCount)/\(totalKnownCount)" }
        return "本次已移窗 \(store.moveCount) 次"
    }

    // MARK: - App List

    private var appListSection: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 6) {
                if totalKnownCount == 0 {
                    VStack(spacing: 8) {
                        Image(systemName: "macwindow.badge.plus")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                        Text("尚未添加需要辅助拖动的应用")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("点左下角「+ 添加应用」选取首个应用；或在系统设置「隐私与安全 → 系统与 App 保护覆盖」找到 Glider.app 点右侧 ⓘ → 左下角 + 选应用 → 权限改为「始终」→ 点「完成」，2 秒内自动同步。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 18)
                } else {
                    HStack {
                        Text("运行中的应用 (\(store.runningApps.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("单应用开关")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 2)

                    if store.runningApps.isEmpty {
                        Text("当前没有已授权的目标应用在运行")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 14)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(store.runningApps) { item in
                                appRow(item)
                            }
                        }
                    }

                    if !store.inactiveApps.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showInactive.toggle()
                            }
                        } label: {
                            HStack {
                                Text(store.inactiveApps.contains(where: { !$0.isAllowed })
                                     ? "未打开的应用 (\(store.inactiveApps.count))"
                                     : "未打开的已授权应用 (\(store.inactiveApps.count))")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: showInactive ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)

                        if showInactive {
                            VStack(spacing: 4) {
                                ForEach(store.inactiveApps) { item in
                                    appRow(item)
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxHeight: showInactive ? 330 : 256)
        .fixedSize(horizontal: false, vertical: false)
    }

    private func appRow(_ item: AppRowItem) -> some View {
        HStack(spacing: 9) {
            Image(nsImage: AppCatalog.appIcon(forBundleID: item.id))
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .opacity(item.isEnabled && item.isAllowed && !store.globalPaused ? 1.0 : 0.45)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(item.isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if item.isRunning && item.isAllowed && item.isEnabled && !store.globalPaused {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 5.5, height: 5.5)
                    }
                }

                if !item.isAllowed {
                    Button {
                        store.onRequestAppAccess?(item)
                    } label: {
                        HStack(spacing: 3) {
                            Text("待授权 · 去授权")
                                .font(.system(size: 10, weight: .medium))
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                    .help("为 \(item.name) 请求单项授权或打开「隐私与安全」")
                } else if !item.isEnabled {
                    Text("已暂停接管")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else if item.isRecent {
                    Text("最近移窗")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            if !item.isAllowed {
                Button {
                    store.onRemoveApp?(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("移除此未授权应用")
            }

            Toggle("", isOn: Binding(
                get: { item.isEnabled },
                set: { enabled in store.onToggleAppEnabled?(item, enabled) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(!item.isAllowed)
            .help(item.isEnabled ? "暂停接管 \(item.name)" : "恢复接管 \(item.name)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            Color.primary.opacity(item.isRunning ? 0.04 : 0.022),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    // MARK: - Footer Actions

    private var footerSection: some View {
        HStack(spacing: 7) {
            if store.usesSystemSettingsAddFlow {
                Button {
                    store.onOpenPrivacySettings?()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("添加应用")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "arrow.up.forward")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("打开「系统与 App 保护覆盖」：\n1. 找到 Glider.app 点右侧 ⓘ\n2. 左下角点 + 选取应用\n3. 将右侧下拉框设为「始终」（不能选「先请求许可」）并点「完成」\nGlider 会在 2 秒内自动同步")

                Text("点 ⓘ → + → 选「始终」")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Menu {
                    if store.availableRunningNormal.isEmpty && store.availableRunningWeb.isEmpty {
                        Text("没有尚未添加的运行中应用")
                    } else {
                        Section("快捷添加运行中的应用") {
                            ForEach(store.availableRunningNormal, id: \.bundleID) { entry in
                                Button(entry.name) { store.onAddRunningApp?(entry) }
                            }
                        }
                        if !store.availableRunningWeb.isEmpty {
                            Section("Chrome 网页应用") {
                                ForEach(store.availableRunningWeb, id: \.bundleID) { entry in
                                    Button(entry.name) { store.onAddRunningApp?(entry) }
                                }
                            }
                        }
                    }
                    Divider()
                    Button("从文件夹选取应用…") { store.onPickApplications?() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("添加应用")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
                .menuStyle(.borderlessButton)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .fixedSize()

                Button {
                    store.onOpenPrivacySettings?()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "hand.raised")
                            .font(.system(size: 11))
                        Text("隐私设置")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            Menu {
                if store.missingAuthCount > 0 {
                    Button("请求缺少的单项授权…") { store.onRequestMissingAccess?() }
                    Divider()
                }
                if store.usesSystemSettingsAddFlow {
                    Button("在「隐私与安全」中管理应用…") { store.onOpenPrivacySettings?() }
                }
                Button("添加与授权步骤…") { store.onShowSetupGuide?() }
                Button("在访达中显示 Glider") { store.onRevealInFinder?() }
                Divider()
                Button("退出 Glider") { store.onQuit?() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 28, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .fixedSize()
        }
    }
}
