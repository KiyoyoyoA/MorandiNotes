import SwiftUI
import AppKit

/// 闪念胶囊悬浮窗形态（圆形收起态 / 悬停滑出展开区 / 药丸常态 / 录音展开态）
enum CapsuleLayoutMode: Equatable {
    case orb
    case orbPeeking
    case pill
    case recording
}

/// 胶囊视图与窗口控制器共享的实时悬停/展开状态（支持非激活态可靠悬停感知）
@MainActor
final class FlashCapsuleUIState: ObservableObject {
    @Published var isOrbPeeking: Bool = false
}

/// 闪念胶囊悬浮窗控制器（空白处直拖、纯 GPU 视图宽度展开消除窗口缩放抖动、对齐 Vellum 轻盈阴影）
@MainActor
final class FlashCapsuleWindowController: NSObject, NSWindowDelegate {
    let panel: MorandiPanel
    private let container: HoverTrackingContainerView
    private let uiState = FlashCapsuleUIState()
    private weak var store: NotesStore?
    private var isProgrammaticMove = false
    private var isDraggingOrb = false
    private var currentMode: CapsuleLayoutMode
    private var peekEnterWorkItem: DispatchWorkItem?
    private var peekLeaveWorkItem: DispatchWorkItem?
    private var shrinkPanelWorkItem: DispatchWorkItem?
    private var suppressPeekUntil: Date = .distantPast

    /// 透明阴影留白边（关掉系统重黑阴影，用柔和轻量自定义阴影，浅色底通透干净）
    static let shadowInset: CGFloat = 12

    static let orbContentSize = NSSize(width: 48, height: 48)
    static let orbPeekContentSize = NSSize(width: 66, height: 48)
    static let pillContentSize = NSSize(width: 230, height: 48)
    static let expandedContentSize = NSSize(width: 356, height: 184)

    /// 记录非录音态时的稳定锚点（左边缘 + 底边缘），保证展开/收回与录音结束时原点零偏移
    private var restingOrigin: NSPoint

    init(store: NotesStore) {
        self.store = store
        let initialMode: CapsuleLayoutMode = store.settings.capsuleCollapsed ? .orb : .pill
        self.currentMode = initialMode
        let contentSize = Self.contentSize(for: initialMode)
        let pad = Self.shadowInset
        let initialPanelSize = NSSize(width: contentSize.width + pad * 2, height: contentSize.height + pad * 2)

        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultX = vf.midX - initialPanelSize.width / 2
        let defaultY = vf.minY + 26 - pad
        let savedX = store.settings.capsuleX ?? defaultX
        let savedY = store.settings.capsuleY ?? defaultY
        self.restingOrigin = NSPoint(x: savedX, y: savedY)

        let initialRect = NSRect(origin: restingOrigin, size: initialPanelSize)
        let panel = MorandiPanel(
            contentRect: initialRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // 关闭 macOS 默认厚重灰黑窗口阴影与深边，改由视图内柔和轻量阴影绘制（对齐 Vellum 通透质感）
        panel.hasShadow = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = HoverTrackingContainerView(frame: NSRect(origin: .zero, size: initialPanelSize))
        container.autoresizingMask = [.width, .height]
        container.customTrackingRect = NSRect(x: pad, y: pad, width: contentSize.width, height: contentSize.height)

        self.panel = panel
        self.container = container
        super.init()

        panel.delegate = self

        container.onMouseEntered = { [weak self] in
            Task { @MainActor in
                self?.handlePointerEntered()
            }
        }
        container.onMouseExited = { [weak self] in
            Task { @MainActor in
                self?.handlePointerExited()
            }
        }

        let view = FlashCapsuleView(
            store: store,
            uiState: uiState,
            onPrepareExpandMode: { [weak self] mode in
                self?.prepareCanvasIfGrowing(for: mode)
            },
            onLayoutModeChanged: { [weak self] mode in
                self?.transition(to: mode)
            },
            onOrbDragStateChanged: { [weak self] dragging in
                self?.handleOrbDragStateChanged(dragging)
            },
            onManualCollapseRequested: { [weak self] in
                self?.suppressPeekUntil = Date().addingTimeInterval(0.38)
                self?.peekEnterWorkItem?.cancel()
                self?.peekLeaveWorkItem?.cancel()
                self?.uiState.isOrbPeeking = false
            },
            onDragEnded: { [weak self] _ in
                self?.saveCurrentOrigin()
            }
        )
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)
        panel.contentView = container
    }

    static func contentSize(for mode: CapsuleLayoutMode) -> NSSize {
        switch mode {
        case .orb:        return orbContentSize
        case .orbPeeking: return orbPeekContentSize
        case .pill:       return pillContentSize
        case .recording:  return expandedContentSize
        }
    }

    func show() {
        panel.orderFront(nil)
    }

    func hide() {
        peekEnterWorkItem?.cancel()
        peekLeaveWorkItem?.cancel()
        shrinkPanelWorkItem?.cancel()
        uiState.isOrbPeeking = false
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

    private var visibleCapsuleScreenFrame: NSRect {
        let pad = Self.shadowInset
        let visible = Self.contentSize(for: currentMode)
        return NSRect(
            x: panel.frame.minX + pad,
            y: panel.frame.minY + pad,
            width: visible.width,
            height: visible.height
        )
    }

    private func handlePointerEntered() {
        peekLeaveWorkItem?.cancel()
        guard let store,
              store.settings.capsuleCollapsed,
              !isDraggingOrb,
              currentMode == .orb,
              Date() >= suppressPeekUntil else { return }

        peekEnterWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self,
                      let store = self.store,
                      store.settings.capsuleCollapsed,
                      !self.isDraggingOrb,
                      self.currentMode == .orb,
                      self.visibleCapsuleScreenFrame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) else { return }
                // 先一步扩大透明窗口画布（左下角原点零偏移），再触发 SwiftUI 宽度展开，彻底消除首帧挤压抖动
                self.prepareCanvasIfGrowing(for: .orbPeeking)
                self.uiState.isOrbPeeking = true
            }
        }
        peekEnterWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: work)
    }

    private func handlePointerExited() {
        peekEnterWorkItem?.cancel()
        guard uiState.isOrbPeeking else { return }

        peekLeaveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.uiState.isOrbPeeking else { return }
                let mouse = NSEvent.mouseLocation
                if !self.visibleCapsuleScreenFrame.insetBy(dx: -4, dy: -4).contains(mouse) {
                    self.uiState.isOrbPeeking = false
                }
            }
        }
        peekLeaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    private func handleOrbDragStateChanged(_ dragging: Bool) {
        isDraggingOrb = dragging
        if dragging {
            peekEnterWorkItem?.cancel()
            peekLeaveWorkItem?.cancel()
            suppressPeekUntil = Date().addingTimeInterval(0.32)
            if uiState.isOrbPeeking {
                uiState.isOrbPeeking = false
            }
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

    private func panelSize(for mode: CapsuleLayoutMode) -> NSSize {
        let content = Self.contentSize(for: mode)
        let pad = Self.shadowInset * 2
        return NSSize(width: content.width + pad, height: content.height + pad)
    }

    private func updateTrackingRect(for mode: CapsuleLayoutMode) {
        let pad = Self.shadowInset
        let content = Self.contentSize(for: mode)
        container.customTrackingRect = NSRect(x: pad, y: pad, width: content.width, height: content.height)
    }

    /// 变宽前提前同步扩好透明窗口画布（左下角锚定不动），确保 SwiftUI 展开动画首帧绝不溢出或挤压圆钮
    private func prepareCanvasIfGrowing(for nextMode: CapsuleLayoutMode) {
        guard nextMode != .recording else { return }
        shrinkPanelWorkItem?.cancel()
        let pad = Self.shadowInset
        let targetPanelSize = panelSize(for: nextMode)
        let currentFrame = panel.frame
        let vf = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let clampedX = min(max(vf.minX + 12 - pad, currentFrame.minX), vf.maxX - targetPanelSize.width - 12 + pad)
        let clampedY = min(max(vf.minY + 12 - pad, currentFrame.minY), vf.maxY - targetPanelSize.height - 12 + pad)
        let targetRect = NSRect(x: clampedX, y: clampedY, width: targetPanelSize.width, height: targetPanelSize.height)

        if targetRect.width > currentFrame.width || abs(targetRect.minX - currentFrame.minX) > 0.5 {
            isProgrammaticMove = true
            panel.setFrame(targetRect, display: true, animate: false)
            isProgrammaticMove = false
        }
    }

    private func transition(to nextMode: CapsuleLayoutMode) {
        let previousMode = currentMode
        guard previousMode != nextMode else { return }
        currentMode = nextMode
        shrinkPanelWorkItem?.cancel()

        let pad = Self.shadowInset
        let targetPanelSize = panelSize(for: nextMode)
        let currentFrame = panel.frame
        let vf = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // 1) 横向形态切换（圆形 ⇄ 微探头 ⇄ 完整药丸）：
        //    彻底禁止 NSWindow.animator().setFrame 与 SwiftUI 同时动画（避免左端麦克风圆钮亚像素抖动）：
        //    - 变宽：同步一步到位扩大透明窗口画布（左下角原点零变动），由 SwiftUI 内部以 GPU 动画丝滑向右伸展；
        //    - 变窄：保持画布不动让 SwiftUI 先平滑收回，待动画结束后再静默裁掉右侧多余透明区域。
        if previousMode != .recording && nextMode != .recording {
            let rawX = (nextMode == .orb) ? restingOrigin.x : currentFrame.minX
            let rawY = currentFrame.minY
            let clampedX = min(max(vf.minX + 12 - pad, rawX), vf.maxX - targetPanelSize.width - 12 + pad)
            let clampedY = min(max(vf.minY + 12 - pad, rawY), vf.maxY - targetPanelSize.height - 12 + pad)
            let targetRect = NSRect(x: clampedX, y: clampedY, width: targetPanelSize.width, height: targetPanelSize.height)

            if nextMode == .orb || nextMode == .pill {
                restingOrigin = targetRect.origin
            }

            let isGrowing = targetRect.width > currentFrame.width || abs(targetRect.minX - currentFrame.minX) > 0.5
            if isGrowing {
                isProgrammaticMove = true
                panel.setFrame(targetRect, display: true, animate: false)
                isProgrammaticMove = false
                updateTrackingRect(for: nextMode)
                if nextMode == .orb || nextMode == .pill {
                    saveCurrentOrigin()
                }
            } else {
                // 先更新悬停热区，待 SwiftUI 收回动画完成后静默收缩透明窗口边界
                updateTrackingRect(for: nextMode)
                let work = DispatchWorkItem { [weak self] in
                    Task { @MainActor in
                        guard let self, self.currentMode == nextMode else { return }
                        self.isProgrammaticMove = true
                        self.panel.setFrame(targetRect, display: true, animate: false)
                        self.isProgrammaticMove = false
                        self.updateTrackingRect(for: nextMode)
                        if nextMode == .orb || nextMode == .pill {
                            self.saveCurrentOrigin()
                        }
                    }
                }
                shrinkPanelWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
            }
            return
        }

        // 2) 进入 / 退出录音大面板
        let rawX: CGFloat
        let rawY: CGFloat
        if nextMode == .recording {
            if previousMode != .orbPeeking {
                restingOrigin = currentFrame.origin
            }
            let visibleMidX = currentFrame.minX + pad + Self.contentSize(for: previousMode).width / 2
            rawX = visibleMidX - targetPanelSize.width / 2
            rawY = currentFrame.minY
        } else {
            rawX = restingOrigin.x
            rawY = restingOrigin.y
        }

        let clampedX = min(max(vf.minX + 12 - pad, rawX), vf.maxX - targetPanelSize.width - 12 + pad)
        let clampedY = min(max(vf.minY + 12 - pad, rawY), vf.maxY - targetPanelSize.height - 12 + pad)
        let targetRect = NSRect(x: clampedX, y: clampedY, width: targetPanelSize.width, height: targetPanelSize.height)

        if nextMode == .orb || nextMode == .pill {
            restingOrigin = targetRect.origin
        }

        isProgrammaticMove = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetRect, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.isProgrammaticMove = false
                self?.updateTrackingRect(for: nextMode)
                if nextMode == .orb || nextMode == .pill {
                    self?.saveCurrentOrigin()
                }
            }
        })
    }

    func saveCurrentOrigin() {
        guard let store, currentMode == .orb || currentMode == .pill else { return }
        restingOrigin = panel.frame.origin
        store.settings.capsuleX = Double(restingOrigin.x)
        store.settings.capsuleY = Double(restingOrigin.y)
        store.scheduleSave()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove else { return }
        saveCurrentOrigin()
    }
}

/// 录音圆钮专用原生交互层：精准区分「拖动移位 / 轻点录音 / 长按说话松手即存 / 右键菜单」，在圆形与药丸态全程常驻不重建
private struct OrbInteractionArea: NSViewRepresentable {
    var isCollapsed: Bool
    var onTapRecord: () -> Void
    var onHoldRecordStart: () -> Void
    var onHoldRecordEnd: () -> Void
    var onDragStateChanged: ((Bool) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?
    var onToggleCollapse: () -> Void
    var onCreateNewNote: () -> Void
    var onHideCapsule: () -> Void

    func makeNSView(context: Context) -> OrbInteractionNSView {
        let view = OrbInteractionNSView()
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: OrbInteractionNSView, context: Context) {
        apply(to: nsView)
    }

    private func apply(to view: OrbInteractionNSView) {
        view.isCollapsed = isCollapsed
        view.onTapRecord = onTapRecord
        view.onHoldRecordStart = onHoldRecordStart
        view.onHoldRecordEnd = onHoldRecordEnd
        view.onDragStateChanged = onDragStateChanged
        view.onDragEnded = onDragEnded
        view.onToggleCollapse = onToggleCollapse
        view.onCreateNewNote = onCreateNewNote
        view.onHideCapsule = onHideCapsule
    }

    final class OrbInteractionNSView: NSView {
        var isCollapsed: Bool = true
        var onTapRecord: (() -> Void)?
        var onHoldRecordStart: (() -> Void)?
        var onHoldRecordEnd: (() -> Void)?
        var onDragStateChanged: ((Bool) -> Void)?
        var onDragEnded: ((NSPoint) -> Void)?
        var onToggleCollapse: (() -> Void)?
        var onCreateNewNote: (() -> Void)?
        var onHideCapsule: (() -> Void)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .pointingHand)
        }

        override func rightMouseDown(with event: NSEvent) {
            let menu = NSMenu()
            let toggleItem = NSMenuItem(
                title: isCollapsed ? "展开为胶囊条" : "收起为录音圆形",
                action: #selector(handleToggleCollapse),
                keyEquivalent: ""
            )
            toggleItem.target = self
            menu.addItem(toggleItem)

            let noteItem = NSMenuItem(title: "新建莫兰迪便签", action: #selector(handleNewNote), keyEquivalent: "")
            noteItem.target = self
            menu.addItem(noteItem)

            menu.addItem(NSMenuItem.separator())

            let hideItem = NSMenuItem(title: "隐藏闪念胶囊", action: #selector(handleHide), keyEquivalent: "")
            hideItem.target = self
            menu.addItem(hideItem)

            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }

        @objc private func handleToggleCollapse() { onToggleCollapse?() }
        @objc private func handleNewNote() { onCreateNewNote?() }
        @objc private func handleHide() { onHideCapsule?() }

        override func mouseDown(with event: NSEvent) {
            guard let window else {
                super.mouseDown(with: event)
                return
            }

            let startMouse = NSEvent.mouseLocation
            let startOrigin = window.frame.origin
            let holdDeadline = Date().addingTimeInterval(0.28)
            var didDrag = false
            var didStartHoldRecord = false
            var latestMouse = startMouse

            while true {
                let waitUntil: Date = (didDrag || didStartHoldRecord) ? .distantFuture : holdDeadline
                let nextEvent = window.nextEvent(
                    matching: [.leftMouseDragged, .leftMouseUp],
                    until: waitUntil,
                    inMode: .eventTracking,
                    dequeue: true
                )

                if nextEvent == nil {
                    // 按住原地超过 0.28s：进入长按说话模式
                    if !didDrag && !didStartHoldRecord {
                        didStartHoldRecord = true
                        onHoldRecordStart?()
                    }
                    continue
                }

                guard let ev = nextEvent else { break }
                latestMouse = NSEvent.mouseLocation
                let dx = latestMouse.x - startMouse.x
                let dy = latestMouse.y - startMouse.y

                if !didStartHoldRecord {
                    if !didDrag && hypot(dx, dy) > 4.0 {
                        didDrag = true
                        onDragStateChanged?(true)
                        NSCursor.closedHand.push()
                    }
                    if didDrag {
                        window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
                    }
                }

                if ev.type == .leftMouseUp {
                    break
                }
            }

            if didDrag {
                NSCursor.pop()
                onDragStateChanged?(false)
                onDragEnded?(latestMouse)
            } else if didStartHoldRecord {
                onHoldRecordEnd?()
            } else {
                onTapRecord?()
            }
        }
    }
}

/// 胶囊内液态玻璃极简图标按钮（常态纯净无圆底，悬停浮现轻透玻璃微光）
private struct CapsuleIconButton: View {
    let systemName: String
    let iconSize: CGFloat
    let weight: Font.Weight
    let foreground: Color
    let isDark: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: weight))
                .foregroundStyle(isHovering ? foreground.opacity(1.0) : foreground.opacity(0.78))
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(
                        isHovering
                            ? (isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.46))
                            : Color.clear
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .help(helpText)
    }
}

/// 闪念胶囊 SwiftUI 界面（空白处直拖、单圆钮常驻零抖动、圆形悬停微微探出展开箭头）
struct FlashCapsuleView: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var uiState: FlashCapsuleUIState
    var onPrepareExpandMode: ((CapsuleLayoutMode) -> Void)? = nil
    var onLayoutModeChanged: (CapsuleLayoutMode) -> Void
    var onOrbDragStateChanged: ((Bool) -> Void)? = nil
    var onManualCollapseRequested: (() -> Void)? = nil
    var onDragEnded: ((NSPoint) -> Void)? = nil

    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var pulseScale: CGFloat = 1.0
    @State private var copiedToast = false
    @State private var isHoveringPeekExpand = false
    @State private var isHoveringOrb = false

    private var isDark: Bool { colorScheme == .dark }
    private var isCapsuleActive: Bool {
        (speech.isRecording && speech.currentTarget == .capsule) || speech.errorMessage != nil
    }

    private var isCollapsed: Bool {
        store.settings.capsuleCollapsed
    }

    private var currentLayoutMode: CapsuleLayoutMode {
        if isCapsuleActive { return .recording }
        if isCollapsed {
            return uiState.isOrbPeeking ? .orbPeeking : .orb
        }
        return .pill
    }

    private var visibleContentSize: NSSize {
        FlashCapsuleWindowController.contentSize(for: currentLayoutMode)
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
        ZStack(alignment: .bottomLeading) {
            Color.clear

            ZStack(alignment: .leading) {
                MorandiGlassBackground(
                    palette: .oatCream,
                    opacityLevel: isCapsuleActive ? (isDark ? 0.50 : 0.52) : (isDark ? 0.34 : 0.34),
                    cornerRadius: isCapsuleActive ? 22 : 24,
                    useCircularCornerStyle: !isCapsuleActive,
                    showLightOuterHairline: true,
                    preset: isCapsuleActive ? .noteLuminous : .controlCapsule,
                    interactiveGlass: !isCapsuleActive
                )

                if currentLayoutMode == .recording {
                    WindowDragArea(showHandCursor: false, onDragEnded: onDragEnded)
                    expandedRecordingBody
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    unifiedCapsuleBar
                }
            }
            .frame(width: visibleContentSize.width, height: visibleContentSize.height, alignment: .leading)
            // 对齐 Vellum 轻盈通透浮层阴影：浅色底只留极淡空气感投影，彻底告别 macOS 默认灰黑重阴影
            .shadow(
                color: Color.black.opacity(isDark ? 0.28 : 0.085),
                radius: isDark ? 7 : 6,
                x: 0,
                y: 2
            )
            .padding(FlashCapsuleWindowController.shadowInset)
            .animation(.easeOut(duration: 0.16), value: currentLayoutMode)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .onChange(of: currentLayoutMode) { _, mode in
            onLayoutModeChanged(mode)
            if mode == .recording {
                uiState.isOrbPeeking = false
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulseScale = 1.18
                }
            } else {
                pulseScale = 1.0
            }
        }
    }

    private func setCollapsed(_ collapsed: Bool) {
        guard store.settings.capsuleCollapsed != collapsed else { return }
        if collapsed {
            onManualCollapseRequested?()
        } else {
            // 展开为药丸前先同步扩好窗口画布，保证左端圆钮零位移
            onPrepareExpandMode?(.pill)
            uiState.isOrbPeeking = false
        }
        isHoveringPeekExpand = false
        store.settings.capsuleCollapsed = collapsed
        store.saveImmediately()
    }

    // MARK: - 统一单实体胶囊（纯圆 / 微探头 / 完整药丸共享同一个固定不动的左端录音圆钮，0.0px 抖动）

    private var unifiedCapsuleBar: some View {
        ZStack(alignment: .leading) {
            if currentLayoutMode == .pill {
                // 空白处直接按住拖动即可，不显示令人误解的抓手光标
                WindowDragArea(showHandCursor: false, onDragEnded: onDragEnded)
            }

            // 1) 右侧扩展内容区（严格位于 x=48 之后，随胶囊宽度裁剪平滑显隐，绝不推动左端圆钮）
            if currentLayoutMode == .orbPeeking {
                Button {
                    setCollapsed(false)
                } label: {
                    Image(systemName: "chevron.compact.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isHoveringPeekExpand ? primaryText : secondaryText.opacity(0.85))
                        .frame(width: 18, height: 48)
                        .padding(.trailing, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.10)) {
                        isHoveringPeekExpand = hovering
                    }
                }
                .help("展开闪念胶囊")
                .padding(.leading, 48)
                .transition(.opacity)
            } else if currentLayoutMode == .pill {
                HStack(spacing: 0) {
                    // 极淡光学竖分割丝，温柔分隔左端纯玻璃麦克风区与文字操作区
                    Rectangle()
                        .fill(primaryText.opacity(isDark ? 0.14 : 0.10))
                        .frame(width: 0.75, height: 20)
                        .padding(.trailing, 10)
                        .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(copiedToast ? "已复制 ✓" : "闪念胶囊")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                        Text("⌥ Space")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                    }
                    .allowsHitTesting(false)

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        // 新建便签（带加号的便签图标，与右侧窗口控制留出轻微自然间距）
                        CapsuleIconButton(
                            systemName: "note.text.badge.plus",
                            iconSize: 12.5,
                            weight: .medium,
                            foreground: secondaryText,
                            isDark: isDark,
                            helpText: "新建空白莫兰迪便签"
                        ) {
                            let note = store.createNote()
                            AppDelegate.shared?.openWindowForNote(note, makeKey: true)
                        }
                        .padding(.trailing, 3)

                        // 收起为纯录音圆形（与悬停微探头的展开箭头严格镜像）
                        CapsuleIconButton(
                            systemName: "chevron.left",
                            iconSize: 11,
                            weight: .semibold,
                            foreground: secondaryText,
                            isDark: isDark,
                            helpText: "收起为录音圆形"
                        ) {
                            setCollapsed(true)
                        }

                        // 关闭（隐藏闪念胶囊，可从菜单栏重新开启）
                        CapsuleIconButton(
                            systemName: "xmark",
                            iconSize: 10.5,
                            weight: .semibold,
                            foreground: secondaryText,
                            isDark: isDark,
                            helpText: "隐藏闪念胶囊"
                        ) {
                            AppDelegate.shared?.toggleCapsuleVisibility()
                        }
                    }
                }
                .padding(.leading, 48)
                .padding(.trailing, 9)
                .frame(width: FlashCapsuleWindowController.pillContentSize.width, height: 48)
                .transition(.opacity)
            }

            // 2) 左端 48×48 常驻纯玻璃麦克风区（去掉突兀实色红圆点，常态纯净通透，悬停轻亮玻璃光晕）
            ZStack {
                OrbInteractionArea(
                    isCollapsed: isCollapsed,
                    onTapRecord: {
                        if speech.isRecording && speech.currentTarget == .capsule {
                            speech.stopRecording()
                        } else if !speech.isRecording {
                            SpeechManager.shared.startRecording(target: .capsule) { text in
                                FlashCapsuleWindowController.commitCapturedText(text, store: store)
                            }
                        }
                    },
                    onHoldRecordStart: {
                        if !speech.isRecording {
                            SpeechManager.shared.startRecording(target: .capsule) { text in
                                FlashCapsuleWindowController.commitCapturedText(text, store: store)
                            }
                        }
                    },
                    onHoldRecordEnd: {
                        if speech.isRecording && speech.currentTarget == .capsule {
                            speech.stopRecording()
                        }
                    },
                    onDragStateChanged: onOrbDragStateChanged,
                    onDragEnded: onDragEnded,
                    onToggleCollapse: {
                        setCollapsed(!isCollapsed)
                    },
                    onCreateNewNote: {
                        let note = store.createNote()
                        AppDelegate.shared?.openWindowForNote(note, makeKey: true)
                    },
                    onHideCapsule: {
                        AppDelegate.shared?.toggleCapsuleVisibility()
                    }
                )

                ZStack {
                    if isHoveringOrb {
                        Circle()
                            .fill(Color.white.opacity(isDark ? 0.14 : 0.48))
                            .frame(width: 34, height: 34)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(isDark ? 0.24 : 0.80), lineWidth: 0.7)
                            )
                            .transition(.opacity)
                    }

                    Image(systemName: "mic.fill")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(primaryText.opacity(isHoveringOrb ? 1.0 : 0.86))
                }
                .allowsHitTesting(false)
            }
            .frame(width: 48, height: 48)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHoveringOrb = hovering
                }
            }
            .help("轻点或长按录音（⌥Space）· 拖动移位")
        }
        .frame(width: visibleContentSize.width, height: 48, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .circular))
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
                // 顶部录音状态指示灯与声波（提交与取消统一收口至底部操作栏）
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.24))
                            .frame(width: 34, height: 34)
                            .scaleEffect(pulseScale)
                        Circle()
                            .fill(accentColor)
                            .frame(width: 26, height: 26)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .allowsHitTesting(false)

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

                // 实时语音转文字内容区（同心圆角 12pt，轻雾衬底）
                ScrollView {
                    Text(speech.liveText.isEmpty ? "开始说话，文字会实时浮现…" : speech.liveText)
                        .font(.system(size: 13.5, design: .rounded))
                        .foregroundStyle(speech.liveText.isEmpty ? secondaryText.opacity(0.75) : primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(Color.white.opacity(isDark ? 0.08 : 0.38))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(isDark ? 0.12 : 0.55), lineWidth: 0.65)
                )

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
}
