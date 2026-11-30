import SwiftUI
import AppKit

/// 闪念胶囊悬浮窗控制器（可拖动、可置顶、录音时自动向上平滑展开）
@MainActor
final class FlashCapsuleWindowController: NSObject, NSWindowDelegate {
    let panel: MorandiPanel
    private weak var store: NotesStore?
    private var isProgrammaticMove = false

    private let compactSize = NSSize(width: 288, height: 48)
    private let expandedSize = NSSize(width: 356, height: 184)

    private var anchorOrigin: NSPoint

    init(store: NotesStore) {
        self.store = store

        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultX = vf.midX - compactSize.width / 2
        let defaultY = vf.minY + 26
        let savedX = store.settings.capsuleX ?? defaultX
        let savedY = store.settings.capsuleY ?? defaultY
        self.anchorOrigin = NSPoint(x: savedX, y: savedY)

        let initialRect = NSRect(origin: anchorOrigin, size: compactSize)
        let panel = MorandiPanel(
            contentRect: initialRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        self.panel = panel
        super.init()

        panel.delegate = self

        let view = FlashCapsuleView(
            store: store,
            onLayoutExpandedChanged: { [weak self] expanded in
                self?.resizeKeepingBottomAnchored(expanded: expanded)
            },
            onDragEnded: { [weak self] _ in
                self?.saveCurrentOrigin()
            }
        )
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = NSRect(origin: .zero, size: compactSize)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
    }

    func show() {
        panel.orderFront(nil)
    }

    func hide() {
        panel.orderOut(nil)
    }

    func toggleVoiceRecording() {
        let speech = SpeechManager.shared
        if speech.isRecording && speech.currentTarget == .capsule {
            speech.stopRecording()
        } else {
            show()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            startCapsuleRecording()
        }
    }

    func startCapsuleRecording() {
        guard let store else { return }
        SpeechManager.shared.startRecording(target: .capsule) { text in
            Self.commitCapturedText(text, store: store)
        }
    }

    static func commitCapturedText(_ text: String, store: NotesStore) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if store.settings.voiceCreatesNewNote {
            let note = store.createNote(
                title: "闪念灵感",
                content: trimmed,
                palette: .dustyRose
            )
            AppDelegate.shared?.openWindowForNote(note, makeKey: true)
        } else {
            if let existing = store.notes.first(where: { $0.title == "闪念胶囊" }) {
                let timePrefix = Self.currentTimeStamp()
                store.appendVoiceText("[\(timePrefix)] \(trimmed)", to: existing.id)
                AppDelegate.shared?.focusWindowForNote(id: existing.id)
            } else {
                let timePrefix = Self.currentTimeStamp()
                let note = store.createNote(
                    title: "闪念胶囊",
                    content: "[\(timePrefix)] \(trimmed)",
                    palette: .dustyRose
                )
                AppDelegate.shared?.openWindowForNote(note, makeKey: true)
            }
        }
    }

    private static func currentTimeStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }

    private func resizeKeepingBottomAnchored(expanded: Bool) {
        let targetSize = expanded ? expandedSize : compactSize
        let currentFrame = panel.frame
        // 保持底部中心稳定，向上展开
        let newX = currentFrame.midX - targetSize.width / 2
        let newY = currentFrame.minY

        let vf = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let clampedX = min(max(vf.minX + 12, newX), vf.maxX - targetSize.width - 12)
        let clampedY = min(max(vf.minY + 12, newY), vf.maxY - targetSize.height - 12)

        let targetRect = NSRect(x: clampedX, y: clampedY, width: targetSize.width, height: targetSize.height)

        isProgrammaticMove = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetRect, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.isProgrammaticMove = false
            }
        })
    }

    func saveCurrentOrigin() {
        guard let store else { return }
        anchorOrigin = panel.frame.origin
        store.settings.capsuleX = Double(anchorOrigin.x)
        store.settings.capsuleY = Double(anchorOrigin.y)
        store.scheduleSave()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove else { return }
        saveCurrentOrigin()
    }
}

/// 闪念胶囊 SwiftUI 界面（支持轻点开关录音 & 长按说话松开即存）
struct FlashCapsuleView: View {
    @ObservedObject var store: NotesStore
    var onLayoutExpandedChanged: (Bool) -> Void
    var onDragEnded: ((NSPoint) -> Void)? = nil

    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var showOptions = false
    @State private var pressStartTime: Date?
    @State private var pulseScale: CGFloat = 1.0
    @State private var copiedToast = false

    private var isDark: Bool { colorScheme == .dark }
    private var isCapsuleActive: Bool {
        (speech.isRecording && speech.currentTarget == .capsule) || speech.errorMessage != nil
    }

    private var accentColor: Color {
        MorandiPalette.dustyRose.accentColor(isDark: isDark)
    }

    private var primaryText: Color {
        MorandiPalette.oatCream.textColor(isDark: isDark)
    }

    private var secondaryText: Color {
        MorandiPalette.oatCream.secondaryTextColor(isDark: isDark)
    }

    var body: some View {
        ZStack {
            MorandiGlassBackground(
                palette: .oatCream,
                opacityLevel: isDark ? 0.56 : 0.62,
                cornerRadius: isCapsuleActive ? 22 : 24
            )

            WindowDragArea(onDragEnded: onDragEnded)

            if isCapsuleActive {
                expandedRecordingBody
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                compactPillBody
                    .transition(.opacity)
            }
        }
        .onChange(of: isCapsuleActive) { _, active in
            onLayoutExpandedChanged(active)
            if active {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulseScale = 1.18
                }
            } else {
                pulseScale = 1.0
            }
        }
    }

    // MARK: - 常态精致胶囊药丸

    private var compactPillBody: some View {
        HStack(spacing: 10) {
            // 语音胶囊主按钮（支持单击开始/再点结束，以及长按说话松开结束）
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                accentColor,
                                MorandiPalette.mutedLavender.accentColor(isDark: isDark)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 32, height: 32)
                    .shadow(color: accentColor.opacity(0.35), radius: 5, y: 2)

                Image(systemName: "mic.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if pressStartTime == nil {
                            pressStartTime = Date()
                            if !speech.isRecording {
                                SpeechManager.shared.startRecording(target: .capsule) { text in
                                    FlashCapsuleWindowController.commitCapturedText(text, store: store)
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        let heldDuration = Date().timeIntervalSince(pressStartTime ?? Date())
                        pressStartTime = nil
                        // 如果长按超过 0.48 秒，松手即完成记录；轻点一下则保持连续录音直到再点完成
                        if heldDuration >= 0.48 && speech.isRecording {
                            speech.stopRecording()
                        }
                    }
            )
            .help("轻点开始/完成录音，或长按说话松开即存（全局快捷键 ⌥Space）")

            VStack(alignment: .leading, spacing: 1) {
                Text(copiedToast ? "已复制到剪贴板 ✓" : "闪念胶囊")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(primaryText)
                Text("按住或点击说话 · ⌥Space")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(secondaryText)
            }
            .allowsHitTesting(false)

            Spacer(minLength: 2)

            // 快速新建便签
            Button {
                let note = store.createNote()
                AppDelegate.shared?.openWindowForNote(note, makeKey: true)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(primaryText.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("新建空白莫兰迪便签")

            // 胶囊偏好设置
            Button {
                showOptions.toggle()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(secondaryText)
                    .frame(width: 24, height: 26)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showOptions, arrowEdge: .top) {
                capsuleOptionsPopover
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
    }

    // MARK: - 展开态录音与实时转写面板

    private var expandedRecordingBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = speech.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 15))
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                HStack {
                    Button("打开隐私设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("知道了") {
                        speech.errorMessage = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accentColor)
                    .controlSize(.small)
                }
            } else {
                // 顶部录音状态与声波
                HStack(spacing: 10) {
                    Button {
                        speech.stopRecording()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(accentColor.opacity(0.24))
                                .frame(width: 34, height: 34)
                                .scaleEffect(pulseScale)
                            Circle()
                                .fill(accentColor)
                                .frame(width: 26, height: 26)
                            Image(systemName: "stop.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(speech.statusHint.isEmpty ? "正在聆听…" : speech.statusHint)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(primaryText)
                        Text(store.settings.voiceCreatesNewNote ? "完成后将自动生成莫兰迪便签" : "完成后将追加到「闪念胶囊」便签")
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(secondaryText)
                    }

                    Spacer()

                    // 16条实时跃动声波
                    HStack(spacing: 2.5) {
                        ForEach(Array(speech.waveformBars.enumerated()), id: \.offset) { _, val in
                            Capsule()
                                .fill(accentColor)
                                .frame(width: 2.5, height: max(4, val * 22))
                        }
                    }
                    .frame(height: 24)
                    .animation(.linear(duration: 0.055), value: speech.waveformBars)
                }

                // 实时语音转文字内容区
                ScrollView {
                    Text(speech.liveText.isEmpty ? "开始说话，文字会实时浮现…" : speech.liveText)
                        .font(.system(size: 13.5, design: .rounded))
                        .foregroundStyle(speech.liveText.isEmpty ? secondaryText.opacity(0.75) : primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(primaryText.opacity(isDark ? 0.08 : 0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // 底部操作按钮
                HStack(spacing: 8) {
                    Button("取消") {
                        speech.cancelRecording()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("仅复制") {
                        let text = speech.liveText.trimmingCharacters(in: .whitespacesAndNewlines)
                        speech.cancelRecording()
                        if !text.isEmpty {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            copiedToast = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                copiedToast = false
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(speech.liveText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("存入便签") {
                        speech.stopRecording()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accentColor)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 胶囊设置浮层

    private var capsuleOptionsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("闪念胶囊设置")
                .font(.system(size: 12.5, weight: .semibold))

            Toggle(isOn: Binding(
                get: { store.settings.voiceCreatesNewNote },
                set: { newVal in
                    store.settings.voiceCreatesNewNote = newVal
                    store.saveImmediately()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每次语音生成独立新便签")
                        .font(.system(size: 12))
                    Text("关闭则汇总追加到同一张「闪念胶囊」便签")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("日夜模式")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { store.settings.appearanceMode },
                    set: { mode in
                        store.settings.appearanceMode = mode
                        AppearanceHelper.apply(mode)
                        store.saveImmediately()
                    }
                )) {
                    ForEach(AppAppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
        .padding(14)
        .frame(width: 245)
    }
}
