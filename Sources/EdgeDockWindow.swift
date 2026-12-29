import AppKit
import SwiftUI

/// 便签吸附展示四态状态机
enum DockDisplayState: Equatable {
    case floating          // 自由悬浮
    case tucked            // 吸附边缘：28×44 圆方形 + 竖条
    case peekingTitle      // 鼠标悬停：横向滑出浮现便签标题
    case expandedFromDock  // 点击后展开完整便签，移出自动收回
}

/// 每个便签窗口的实时交互状态
@MainActor
final class NoteWindowState: ObservableObject {
    @Published var dockedEdge: DockEdge = .none
    @Published var displayState: DockDisplayState = .floating
    @Published var isHovering: Bool = false
    @Published var pendingSnapEdge: DockEdge = .none
    @Published var isPopoverOpen: Bool = false

    /// 当前是否处于紧凑边缘形态（小圆方形或标题浮现条）
    var isCompactTab: Bool {
        displayState == .tucked || displayState == .peekingTitle
    }
}

/// 支持无边框输入、置顶悬浮及 ⌘V 图片粘贴拦截的自定义 NSPanel
final class MorandiPanel: NSPanel {
    var onPasteImageShortcut: (() -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
            if let handled = onPasteImageShortcut?(), handled {
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// 用于精确追踪鼠标移入/移出的容器视图
final class HoverTrackingContainerView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    var trackingInset: CGFloat = 0
    var customTrackingRect: NSRect? {
        didSet {
            if oldValue != customTrackingRect {
                updateTrackingAreas()
            }
        }
    }
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let rect: NSRect
        var options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .activeAlways
        ]
        if let customTrackingRect {
            rect = customTrackingRect
        } else if trackingInset > 0 {
            rect = bounds.insetBy(dx: trackingInset, dy: trackingInset)
        } else {
            rect = bounds
            options.insert(.inVisibleRect)
        }
        let area = NSTrackingArea(rect: rect, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onMouseExited?()
    }
}

/// 管理单个便签窗口生命周期、置顶状态、持久化几何位置及左右两侧圆方形吸附逻辑
@MainActor
final class StickyNoteWindowController: NSObject, NSWindowDelegate {
    let noteID: UUID
    let panel: MorandiPanel
    let windowState = NoteWindowState()

    private weak var store: NotesStore?
    private var isProgrammaticMove = false
    private var isDragging = false
    private var isPinnedPreference: Bool
    private var collapseWorkItem: DispatchWorkItem?
    private var hoverPeekWorkItem: DispatchWorkItem?
    private var suppressPeekUntil: Date = .distantPast

    /// 吸附后圆方形小耳朵尺寸
    private let tabWidth: CGFloat = 28
    private let tabHeight: CGFloat = 44
    /// 触发左右吸附的窗口与指针阈值
    private let windowSnapThreshold: CGFloat = 20
    private let mouseSnapThreshold: CGFloat = 16
    /// 展开尺寸限制
    private let expandedMinSize = NSSize(width: 220, height: 180)
    private let expandedMaxSize = NSSize(width: 2400, height: 2400)

    private var expandedFrame: NSRect

    init(note: StickyNote, store: NotesStore) {
        self.noteID = note.id
        self.store = store
        self.isPinnedPreference = note.isPinned

        let initialScreen = NSScreen.main ?? NSScreen.screens.first!
        let safeRect = Self.clampFrame(note.rect, inside: initialScreen.visibleFrame, minSize: NSSize(width: 220, height: 180))
        self.expandedFrame = safeRect

        // 仅允许左右两侧吸附，若旧数据记录了上下边缘则自动复位为自由悬浮
        let normalizedEdge: DockEdge = (note.dockedEdge == .left || note.dockedEdge == .right) ? note.dockedEdge : .none
        self.windowState.dockedEdge = normalizedEdge
        self.windowState.displayState = (normalizedEdge == .none) ? .floating : .tucked

        let panel = MorandiPanel(
            contentRect: safeRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // macOS 26+ 使用原生 NSGlassEffectView，关闭旧版 WindowServer 阴影以彻底消除四角灰方框重影
        if #available(macOS 26.0, *) {
            panel.hasShadow = false
        } else {
            panel.hasShadow = true
        }
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.minSize = expandedMinSize
        panel.maxSize = expandedMaxSize

        self.panel = panel
        super.init()

        panel.delegate = self
        panel.onPasteImageShortcut = { [weak self] in
            self?.tryPasteImageFromPasteboard() ?? false
        }
        refreshWindowLevel()

        let container = HoverTrackingContainerView(frame: NSRect(origin: .zero, size: safeRect.size))
        container.autoresizingMask = [.width, .height]

        let rootView = StickyNoteView(
            noteID: note.id,
            store: store,
            windowState: windowState,
            onTogglePin: { [weak self] pinned in
                self?.applyPinnedState(pinned)
            },
            onUndockRequested: { [weak self] in
                self?.undockToCenterIfNeeded()
            },
            onTuckRequested: { [weak self] in
                self?.tuckToEdgeManually()
            },
            onDragBegan: { [weak self] in
                self?.handleDragBegan()
            },
            onDragMoved: { [weak self] mouse in
                self?.handleDragMoved(mouseLocation: mouse)
            },
            onDragEnded: { [weak self] mouse in
                self?.handleDragEnded(mouseLocation: mouse)
            },
            onClicked: { [weak self] in
                self?.handleWindowClicked()
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)
        panel.contentView = container

        container.onMouseEntered = { [weak self] in
            Task { @MainActor in
                self?.handleMouseEntered()
            }
        }
        container.onMouseExited = { [weak self] in
            Task { @MainActor in
                self?.handleMouseExited()
            }
        }

        if safeRect != note.rect || normalizedEdge != note.dockedEdge {
            persistNoteGeometry(rect: safeRect, dockedEdge: normalizedEdge)
        }

        if normalizedEdge != .none {
            tuckToEdge(normalizedEdge, animated: false)
        }
    }

    func show() {
        panel.orderFront(nil)
    }

    func makeKeyAndShow() {
        if windowState.dockedEdge != .none && windowState.isCompactTab {
            expandFromEdge(animated: true, focus: true)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func close() {
        collapseWorkItem?.cancel()
        hoverPeekWorkItem?.cancel()
        panel.close()
    }

    func applyPinnedState(_ pinned: Bool) {
        isPinnedPreference = pinned
        refreshWindowLevel()
    }

    private func refreshWindowLevel() {
        let shouldFloat = isPinnedPreference || (windowState.dockedEdge != .none)
        panel.isFloatingPanel = shouldFloat
        panel.level = shouldFloat ? .floating : .normal
        panel.collectionBehavior = shouldFloat
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.managed]
    }

    func undockToCenterIfNeeded() {
        collapseWorkItem?.cancel()
        hoverPeekWorkItem?.cancel()

        let screen = currentScreen()
        let vf = screen.visibleFrame
        var target = Self.clampFrame(expandedFrame, inside: vf, minSize: expandedMinSize)
        target.origin.x = min(max(vf.minX + 48, target.origin.x), vf.maxX - target.width - 48)
        target.origin.y = min(max(vf.minY + 48, target.origin.y), vf.maxY - target.height - 48)

        windowState.dockedEdge = .none
        windowState.displayState = .floating
        windowState.pendingSnapEdge = .none
        enableResizableStyle(true)
        refreshWindowLevel()
        animateFrame(target)
        persistNoteGeometry(rect: target, dockedEdge: .none)
    }

    /// 手动点击收起箭头，强制结束输入焦点并立即缩回边缘小浮窗
    func tuckToEdgeManually() {
        let edge = windowState.dockedEdge
        guard edge == .left || edge == .right else { return }
        collapseWorkItem?.cancel()
        hoverPeekWorkItem?.cancel()
        suppressPeekUntil = Date().addingTimeInterval(0.45)

        panel.makeFirstResponder(nil)
        if store?.activeEditingNoteID == noteID {
            store?.activeEditingNoteID = nil
        }
        tuckToEdge(edge, animated: true)
    }

    // MARK: - 点击 & 拖动统一入口

    func handleWindowClicked() {
        hoverPeekWorkItem?.cancel()
        if windowState.dockedEdge != .none && windowState.isCompactTab {
            expandFromEdge(animated: true, focus: true)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func handleDragBegan() {
        isDragging = true
        collapseWorkItem?.cancel()
        hoverPeekWorkItem?.cancel()
    }

    func handleDragMoved(mouseLocation: NSPoint) {
        let screen = screenContaining(mouseLocation)
        let vf = screen.visibleFrame
        let detected = detectNearestSideEdge(
            for: panel.frame,
            mouse: mouseLocation,
            in: screen,
            vf: vf,
            windowThreshold: windowSnapThreshold,
            mouseThreshold: mouseSnapThreshold
        )
        if windowState.pendingSnapEdge != detected {
            windowState.pendingSnapEdge = detected
        }
    }

    func handleDragEnded(mouseLocation: NSPoint) {
        isDragging = false
        windowState.pendingSnapEdge = .none

        if windowState.isCompactTab {
            handleDraggedWhileCompact(mouseLocation: mouseLocation)
        } else {
            evaluateEdgeDockingAfterDrag(mouseLocation: mouseLocation)
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticMove, !windowState.isCompactTab else { return }
        expandedFrame = panel.frame
        persistNoteGeometry(rect: expandedFrame, dockedEdge: windowState.dockedEdge)
    }

    func windowDidResignKey(_ notification: Notification) {
        if store?.activeEditingNoteID == noteID {
            store?.activeEditingNoteID = nil
        }
        if windowState.displayState == .expandedFromDock {
            scheduleCollapseToTab(delay: 0.35)
        }
    }

    // MARK: - 左右两侧吸附计算

    private func handleDraggedWhileCompact(mouseLocation: NSPoint) {
        let current = panel.frame
        let screen = screenContaining(mouseLocation)
        let vf = screen.visibleFrame
        let edge = detectNearestSideEdge(
            for: current,
            mouse: mouseLocation,
            in: screen,
            vf: vf,
            windowThreshold: 26,
            mouseThreshold: 24
        )

        if edge == .left || edge == .right {
            windowState.dockedEdge = edge
            var nextExpanded = expandedFrame
            nextExpanded.origin.x = (edge == .left) ? vf.minX : (vf.maxX - nextExpanded.width)
            nextExpanded.origin.y = Self.clamp(current.midY - nextExpanded.height / 2, min: vf.minY + 8, max: vf.maxY - nextExpanded.height - 8)
            expandedFrame = nextExpanded
            refreshWindowLevel()
            persistNoteGeometry(rect: nextExpanded, dockedEdge: edge)
            tuckToEdge(edge, animated: true, on: screen)
        } else {
            // 拖离边缘到桌面中间 -> 取消吸附并展开
            var target = expandedFrame
            target.origin.x = mouseLocation.x - target.width / 2
            target.origin.y = mouseLocation.y - target.height / 2
            target = Self.clampFrame(target, inside: vf, minSize: expandedMinSize)

            expandedFrame = target
            windowState.dockedEdge = .none
            windowState.displayState = .floating
            enableResizableStyle(true)
            refreshWindowLevel()
            animateFrame(target, animated: true)
            persistNoteGeometry(rect: target, dockedEdge: .none)
        }
    }

    private func evaluateEdgeDockingAfterDrag(mouseLocation: NSPoint) {
        let currentFrame = panel.frame
        let screen = screenContaining(mouseLocation)
        let vf = screen.visibleFrame
        let detectedEdge = detectNearestSideEdge(
            for: currentFrame,
            mouse: mouseLocation,
            in: screen,
            vf: vf,
            windowThreshold: windowSnapThreshold,
            mouseThreshold: mouseSnapThreshold
        )

        if detectedEdge == .left || detectedEdge == .right {
            var aligned = currentFrame
            aligned.origin.x = (detectedEdge == .left) ? vf.minX : (vf.maxX - aligned.width)
            aligned.origin.y = Self.clamp(aligned.origin.y, min: vf.minY + 8, max: vf.maxY - aligned.height - 8)

            expandedFrame = aligned
            windowState.dockedEdge = detectedEdge
            refreshWindowLevel()
            persistNoteGeometry(rect: aligned, dockedEdge: detectedEdge)
            tuckToEdge(detectedEdge, animated: true, on: screen)
        } else {
            windowState.dockedEdge = .none
            windowState.displayState = .floating
            enableResizableStyle(true)
            refreshWindowLevel()
            let clamped = Self.clampFrame(currentFrame, inside: vf, minSize: expandedMinSize)
            expandedFrame = clamped
            if clamped != currentFrame {
                animateFrame(clamped, animated: true)
            }
            persistNoteGeometry(rect: clamped, dockedEdge: .none)
        }
    }

    /// 仅检测左右外侧屏幕边缘（多屏环境自动忽略两块显示器中缝）
    private func detectNearestSideEdge(
        for frame: NSRect,
        mouse: NSPoint,
        in screen: NSScreen,
        vf: NSRect,
        windowThreshold: CGFloat,
        mouseThreshold: CGFloat
    ) -> DockEdge {
        var candidates: [(DockEdge, CGFloat)] = []

        if !hasAdjacentScreen(on: .left, of: screen) {
            let dWin = max(0, frame.minX - vf.minX)
            let dMouse = max(0, mouse.x - vf.minX)
            if frame.minX <= vf.minX + windowThreshold || mouse.x <= vf.minX + mouseThreshold {
                candidates.append((.left, min(dWin, dMouse)))
            }
        }

        if !hasAdjacentScreen(on: .right, of: screen) {
            let dWin = max(0, vf.maxX - frame.maxX)
            let dMouse = max(0, vf.maxX - mouse.x)
            if frame.maxX >= vf.maxX - windowThreshold || mouse.x >= vf.maxX - mouseThreshold {
                candidates.append((.right, min(dWin, dMouse)))
            }
        }

        return candidates.min(by: { $0.1 < $1.1 })?.0 ?? .none
    }

    private func hasAdjacentScreen(on edge: DockEdge, of screen: NSScreen) -> Bool {
        let sf = screen.frame
        let probe: NSPoint
        switch edge {
        case .left:  probe = NSPoint(x: sf.minX - 10, y: sf.midY)
        case .right: probe = NSPoint(x: sf.maxX + 10, y: sf.midY)
        default:     return false
        }
        return NSScreen.screens.contains { $0 != screen && $0.frame.contains(probe) }
    }

    // MARK: - 悬停浮现标题 / 移开收回圆方形

    private func handleMouseEntered() {
        windowState.isHovering = true
        collapseWorkItem?.cancel()

        guard windowState.dockedEdge != .none, windowState.displayState == .tucked, !isDragging else { return }
        if Date() < suppressPeekUntil { return }
        if (NSEvent.pressedMouseButtons & 1) != 0 { return }

        hoverPeekWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.windowState.displayState == .tucked, !self.isDragging else { return }
                if self.panel.frame.contains(NSEvent.mouseLocation) {
                    self.peekTitleFromEdge(animated: true)
                }
            }
        }
        hoverPeekWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
    }

    private func handleMouseExited() {
        windowState.isHovering = false
        hoverPeekWorkItem?.cancel()
        guard !isDragging else { return }

        switch windowState.displayState {
        case .peekingTitle:
            scheduleCollapseToTab(delay: 0.16)
        case .expandedFromDock:
            scheduleCollapseToTab(delay: 0.45)
        case .floating, .tucked:
            break
        }
    }

    private func scheduleCollapseToTab(delay: TimeInterval) {
        collapseWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                guard self.windowState.dockedEdge == .left || self.windowState.dockedEdge == .right else { return }
                guard self.windowState.displayState == .peekingTitle || self.windowState.displayState == .expandedFromDock else { return }
                if self.isDragging || self.windowState.isPopoverOpen { return }
                if self.panel.frame.contains(NSEvent.mouseLocation) { return }
                if self.windowState.displayState == .expandedFromDock {
                    if self.store?.activeEditingNoteID == self.noteID { return }
                    if self.store?.recordingNoteID == self.noteID { return }
                }
                if (NSEvent.pressedMouseButtons & 1) != 0 { return }

                self.tuckToEdge(self.windowState.dockedEdge, animated: true)
            }
        }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// 鼠标悬浮在圆方形上时，平滑横向伸展浮现便签标题
    func peekTitleFromEdge(animated: Bool) {
        let edge = windowState.dockedEdge
        guard edge == .left || edge == .right else { return }

        let screen = currentScreen()
        let vf = screen.visibleFrame
        let peekWidth = computeTitlePeekWidth()
        let y = Self.clamp(expandedFrame.midY - tabHeight / 2, min: vf.minY + 8, max: vf.maxY - tabHeight - 8)
        let x: CGFloat = (edge == .left) ? vf.minX : (vf.maxX - peekWidth)
        let targetRect = NSRect(x: x, y: y, width: peekWidth, height: tabHeight)

        enableResizableStyle(false, fixedSize: targetRect.size)
        windowState.displayState = .peekingTitle
        animateFrame(targetRect, animated: animated, duration: 0.18)
    }

    /// 点击圆方形或标题条后，平滑展开完整便签
    func expandFromEdge(animated: Bool, focus: Bool) {
        guard windowState.dockedEdge == .left || windowState.dockedEdge == .right else { return }
        hoverPeekWorkItem?.cancel()
        collapseWorkItem?.cancel()

        let screen = currentScreen()
        let vf = screen.visibleFrame
        expandedFrame = Self.clampFrame(expandedFrame, inside: vf, minSize: expandedMinSize)

        enableResizableStyle(true)
        windowState.displayState = .expandedFromDock
        animateFrame(expandedFrame, animated: animated, duration: 0.22)

        if focus {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// 收回至左/右边缘的 28×44 莫兰迪圆方形
    func tuckToEdge(_ edge: DockEdge, animated: Bool, on targetScreen: NSScreen? = nil) {
        guard edge == .left || edge == .right else { return }
        hoverPeekWorkItem?.cancel()

        let screen = targetScreen ?? currentScreen()
        let vf = screen.visibleFrame
        let y = Self.clamp(expandedFrame.midY - tabHeight / 2, min: vf.minY + 8, max: vf.maxY - tabHeight - 8)
        let x: CGFloat = (edge == .left) ? vf.minX : (vf.maxX - tabWidth)
        let tabRect = NSRect(x: x, y: y, width: tabWidth, height: tabHeight)

        enableResizableStyle(false, fixedSize: tabRect.size)
        windowState.displayState = .tucked
        animateFrame(tabRect, animated: animated, duration: 0.20)
    }

    private func computeTitlePeekWidth() -> CGFloat {
        let title = resolvedPreviewTitle()
        let baseFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let roundedFont: NSFont
        if let desc = baseFont.fontDescriptor.withDesign(.rounded),
           let f = NSFont(descriptor: desc, size: 12.5) {
            roundedFont = f
        } else {
            roundedFont = baseFont
        }
        let textWidth = (title as NSString).size(withAttributes: [.font: roundedFont]).width
        // 按标题实际渲染长度精准伸缩：短标题紧凑（最小 82pt），长标题自动拉长至最多 340pt（约 20 个汉字）
        let dynamicWidth = ceil(textWidth * 1.04) + 60
        return Self.clamp(dynamicWidth, min: 82, max: 340)
    }

    /// 拦截 ⌘V：若剪贴板包含截图或图片文件则直接贴入便签，否则交还给文本粘贴
    private func tryPasteImageFromPasteboard() -> Bool {
        guard let store else { return false }
        let pb = NSPasteboard.general

        // 1) 检查是否复制了本地图片文件（Finder ⌘C）
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let imageURLs = urls.filter { NoteImageStore.isImageFileURL($0) }
            if !imageURLs.isEmpty {
                var added = false
                for url in imageURLs {
                    if let attachment = NoteImageStore.shared.saveImageFile(from: url) {
                        store.addImageAttachment(attachment, to: noteID)
                        added = true
                    }
                }
                if added { return true }
            }
        }

        // 2) 检查是否直接复制了截图或图片像素数据（PNG / TIFF）
        let types = pb.types ?? []
        let hasDirectImage = types.contains(.png) || types.contains(.tiff) || types.contains(NSPasteboard.PasteboardType("public.jpeg"))
        if hasDirectImage {
            if let pngData = pb.data(forType: .png),
               let attachment = NoteImageStore.shared.saveImageData(pngData, label: "剪贴板截图") {
                store.addImageAttachment(attachment, to: noteID)
                return true
            }
            if let tiffData = pb.data(forType: .tiff),
               let attachment = NoteImageStore.shared.saveImageData(tiffData, label: "剪贴板截图") {
                store.addImageAttachment(attachment, to: noteID)
                return true
            }
            if let images = pb.readObjects(forClasses: [NSImage.self]) as? [NSImage],
               let first = images.first,
               let attachment = NoteImageStore.shared.saveImage(first, label: "剪贴板截图") {
                store.addImageAttachment(attachment, to: noteID)
                return true
            }
        }

        return false
    }

    private func resolvedPreviewTitle() -> String {
        guard let note = store?.notes.first(where: { $0.id == noteID }) else { return "未命名便签" }
        let trimmedTitle = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { return trimmedTitle }
        let firstLine = note.content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        let cleaned = firstLine
            .replacingOccurrences(of: "- [ ] ", with: "")
            .replacingOccurrences(of: "- [x] ", with: "")
            .replacingOccurrences(of: "- [X] ", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        return cleaned.isEmpty ? "未命名便签" : cleaned
    }

    private func enableResizableStyle(_ resizable: Bool, fixedSize: NSSize? = nil) {
        if resizable {
            if !panel.styleMask.contains(.resizable) {
                panel.styleMask.insert(.resizable)
            }
            panel.minSize = expandedMinSize
            panel.maxSize = expandedMaxSize
        } else {
            if panel.styleMask.contains(.resizable) {
                panel.styleMask.remove(.resizable)
            }
            if let fixedSize {
                panel.minSize = fixedSize
                panel.maxSize = fixedSize
            }
        }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // macOS 26+ 使用原生 NSGlassEffectView，关闭旧版 WindowServer 阴影以彻底消除四角灰方框重影
        if #available(macOS 26.0, *) {
            panel.hasShadow = false
        } else {
            panel.hasShadow = true
        }
    }

    private func animateFrame(_ target: NSRect, animated: Bool = true, duration: TimeInterval = 0.22) {
        isProgrammaticMove = true
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.isProgrammaticMove = false
                }
            })
        } else {
            panel.setFrame(target, display: true)
            isProgrammaticMove = false
        }
    }

    private func currentScreen() -> NSScreen {
        panel.screen ?? NSScreen.main ?? NSScreen.screens.first!
    }

    private func screenContaining(_ point: NSPoint) -> NSScreen {
        NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? currentScreen()
    }

    private static func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        if maxVal < minVal { return minVal }
        return Swift.min(Swift.max(value, minVal), maxVal)
    }

    private static func clampFrame(_ rect: NSRect, inside vf: NSRect, minSize: NSSize) -> NSRect {
        let w = Swift.min(Swift.max(rect.width, minSize.width), vf.width - 20)
        let h = Swift.min(Swift.max(rect.height, minSize.height), vf.height - 20)
        let x = clamp(rect.origin.x, min: vf.minX, max: vf.maxX - w)
        let y = clamp(rect.origin.y, min: vf.minY, max: vf.maxY - h)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private func persistNoteGeometry(rect: NSRect, dockedEdge: DockEdge) {
        guard let store, var note = store.notes.first(where: { $0.id == noteID }) else { return }
        note.rect = rect
        note.dockedEdge = dockedEdge
        store.updateNote(note)
    }
}
