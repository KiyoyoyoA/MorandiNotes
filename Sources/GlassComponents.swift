import SwiftUI
import AppKit

/// macOS 原生实时磨砂毛玻璃背景封装（macOS 14–15 回退层）
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// macOS 26+ 原生 GPU Liquid Glass 背景封装（将莫兰迪薄光层直接嵌进 NSGlassEffectView.contentView，
/// 由系统玻璃管线按亚像素精确裁切，彻底消除双边框与四角灰重影）
@available(macOS 26.0, *)
struct HostedLiquidGlassBackground<Overlay: View>: NSViewRepresentable {
    var style: NSGlassEffectView.Style = .regular
    var tintColor: NSColor? = nil
    var cornerRadius: CGFloat = 22
    var isInteractive: Bool = false
    @ViewBuilder var overlay: () -> Overlay

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = style
        view.tintColor = tintColor
        view.cornerRadius = cornerRadius
        applyInteractiveIfSupported(to: view)
        view.wantsLayer = true
        view.layer?.masksToBounds = false

        let hosting = NSHostingView(rootView: overlay())
        hosting.translatesAutoresizingMaskIntoConstraints = false
        view.contentView = hosting
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != style {
            nsView.style = style
        }
        nsView.tintColor = tintColor
        if abs(nsView.cornerRadius - cornerRadius) > 0.1 {
            nsView.cornerRadius = cornerRadius
        }
        applyInteractiveIfSupported(to: nsView)
        if let hosting = nsView.contentView as? NSHostingView<Overlay> {
            hosting.rootView = overlay()
        }
    }

    private func applyInteractiveIfSupported(to view: NSGlassEffectView) {
        let selector = Selector(("setEffectIsInteractive:"))
        if view.responds(to: selector) {
            view.setValue(isInteractive, forKey: "effectIsInteractive")
        }
    }
}

/// 无内嵌叠层的轻量原生 Liquid Glass 封装（保留供闪念胶囊等纯透控制件使用）
@available(macOS 26.0, *)
struct NativeLiquidGlassBackground: NSViewRepresentable {
    var style: NSGlassEffectView.Style = .regular
    var tintColor: NSColor? = nil
    var cornerRadius: CGFloat = 22
    var isInteractive: Bool = false

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = style
        view.tintColor = tintColor
        view.cornerRadius = cornerRadius
        applyInteractiveIfSupported(to: view)
        view.wantsLayer = true
        view.layer?.masksToBounds = false
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != style {
            nsView.style = style
        }
        nsView.tintColor = tintColor
        if abs(nsView.cornerRadius - cornerRadius) > 0.1 {
            nsView.cornerRadius = cornerRadius
        }
        applyInteractiveIfSupported(to: nsView)
    }

    private func applyInteractiveIfSupported(to view: NSGlassEffectView) {
        let selector = Selector(("setEffectIsInteractive:"))
        if view.responds(to: selector) {
            view.setValue(isInteractive, forKey: "effectIsInteractive")
        }
    }
}

/// 贴边吸附专用原生液态玻璃封装：
/// 用原生 AppKit 裁切容器（clipsToBounds = true + masksToBounds = true）把靠屏幕边缘侧多伸出 18pt 的
/// NSGlassEffectView 齐边裁平，保证贴屏一侧是利落的纯方直边，朝向桌面一侧是完整 14pt 原生液态玻璃圆角，
/// 在 28×44 ⇄ 标题条横向展开动画中零抖动、零双边残影。
@available(macOS 26.0, *)
struct DockedEdgeLiquidGlassBackground<Overlay: View>: NSViewRepresentable {
    var edge: DockEdge
    var tintColor: NSColor?
    var cornerRadius: CGFloat = 14
    @ViewBuilder var overlay: () -> Overlay

    final class ClipContainerView: NSView {
        let glassView = NSGlassEffectView()
        var edge: DockEdge = .left { didSet { if oldValue != edge { needsLayout = true } } }
        var overshoot: CGFloat = 18

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            clipsToBounds = true
            layer?.masksToBounds = true
            glassView.wantsLayer = true
            glassView.layer?.masksToBounds = false
            addSubview(glassView)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layout() {
            super.layout()
            let b = bounds
            let x: CGFloat = (edge == .left) ? -overshoot : 0
            glassView.frame = NSRect(x: x, y: 0, width: b.width + overshoot, height: b.height)
        }
    }

    func makeNSView(context: Context) -> ClipContainerView {
        let container = ClipContainerView()
        container.edge = edge
        container.glassView.style = .clear
        container.glassView.tintColor = tintColor
        container.glassView.cornerRadius = cornerRadius
        let sel = Selector(("setEffectIsInteractive:"))
        if container.glassView.responds(to: sel) {
            container.glassView.setValue(true, forKey: "effectIsInteractive")
        }
        let hosting = NSHostingView(rootView: overlay())
        hosting.translatesAutoresizingMaskIntoConstraints = false
        container.glassView.contentView = hosting
        return container
    }

    func updateNSView(_ nsView: ClipContainerView, context: Context) {
        nsView.edge = edge
        nsView.glassView.style = .clear
        nsView.glassView.tintColor = tintColor
        if abs(nsView.glassView.cornerRadius - cornerRadius) > 0.1 {
            nsView.glassView.cornerRadius = cornerRadius
        }
        if let hosting = nsView.glassView.contentView as? NSHostingView<Overlay> {
            hosting.rootView = overlay()
        }
        nsView.needsLayout = true
    }
}

/// 液态玻璃材质分级（遵循 Apple Liquid Glass HIG 控制层与内容层分离原则）
enum MorandiGlassPreset {
    /// 莫兰迪柔光玻璃（便签主体、速译剪贴板、设置窗、大图预览）：
    /// 滑块低不透明度区间平滑进入 .clear 光学琉璃，常规区间采用 .regular 原生液态玻璃 + 轻薄莫兰迪奶雾光层
    case noteLuminous
    /// 悬浮控制胶囊（闪念胶囊、边缘吸附小耳朵）：
    /// 原生 .clear 高透折射 + macOS 27 交互光感 + 极轻光学润色
    case controlCapsule
}

/// 莫兰迪液态玻璃卡片背景（macOS 26+ 调用系统原生 NSGlassEffectView，旧版 macOS 自动优雅回退）
struct MorandiGlassBackground: View {
    let palette: MorandiPalette
    let opacityLevel: Double
    var cornerRadius: CGFloat = 22
    var dockedTabEdge: DockEdge = .none
    var useCircularCornerStyle: Bool = false
    var showLightOuterHairline: Bool = false
    var preset: MorandiGlassPreset = .noteLuminous
    var interactiveGlass: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    private var cardShape: UnevenRoundedRectangle {
        let r: CGFloat = cornerRadius
        let style: RoundedCornerStyle = useCircularCornerStyle ? .circular : .continuous
        switch dockedTabEdge {
        case .left:
            return UnevenRoundedRectangle(
                topLeadingRadius: 4,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 15,
                topTrailingRadius: 15,
                style: .continuous
            )
        case .right:
            return UnevenRoundedRectangle(
                topLeadingRadius: 15,
                bottomLeadingRadius: 15,
                bottomTrailingRadius: 4,
                topTrailingRadius: 4,
                style: .continuous
            )
        case .top, .bottom, .none:
            return UnevenRoundedRectangle(
                topLeadingRadius: r,
                bottomLeadingRadius: r,
                bottomTrailingRadius: r,
                topTrailingRadius: r,
                style: style
            )
        }
    }

    private var effectiveNativeRadius: CGFloat {
        switch dockedTabEdge {
        case .left, .right:
            return 15
        case .top, .bottom, .none:
            return cornerRadius
        }
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            modernLiquidGlassBody
        } else {
            legacyFrostedGlassBody
        }
    }

    @available(macOS 26.0, *)
    @ViewBuilder
    private var modernLiquidGlassBody: some View {
        let isDocked = (dockedTabEdge == .left || dockedTabEdge == .right)

        if isDocked {
            // 贴边吸附形态：AppKit 原生裁切容器把靠屏幕边缘侧齐边裁方，朝桌面侧保留完整 14pt 液态玻璃圆角
            let tintAlpha: CGFloat = isDark ? 0.34 : 0.30
            DockedEdgeLiquidGlassBackground(
                edge: dockedTabEdge,
                tintColor: palette.opticalGlassTintColor(isDark: isDark).withAlphaComponent(tintAlpha),
                cornerRadius: 14
            ) {
                palette.luminousGlazeColor(isDark: isDark)
                    .opacity(isDark ? 0.20 : 0.22)
                    .allowsHitTesting(false)
            }
        } else {
            switch preset {
            case .controlCapsule:
                // 闪念胶囊：保持原汁原味的纯透水滴液态玻璃
                ZStack {
                    NativeLiquidGlassBackground(
                        style: .clear,
                        tintColor: palette.opticalGlassTintColor(isDark: isDark).withAlphaComponent(isDark ? 0.16 : 0.13),
                        cornerRadius: effectiveNativeRadius,
                        isInteractive: true
                    )

                    cardShape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.30 : 0.82),
                                    Color.white.opacity(isDark ? 0.06 : 0.18),
                                    Color.white.opacity(isDark ? 0.15 : 0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                        .allowsHitTesting(false)

                    if showLightOuterHairline && !isDark {
                        cardShape
                            .strokeBorder(Color.black.opacity(0.065), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                }

            case .noteLuminous:
                // 便签主体 / 速译面板 / 设置窗 / 图片预览：
                // 1) 薄光层直接嵌在 NSGlassEffectView.contentView 内，与原生玻璃曲率 100% 重合
                // 2) 不再叠画额外的 SwiftUI strokeBorder，完全交由苹果原生液态玻璃单层光学边缘呈现，彻底杜绝双边灰重影
                if opacityLevel <= 0.36 {
                    let t = max(0.0, min(1.0, (opacityLevel - 0.22) / 0.14))
                    let tintAlpha = CGFloat((isDark ? 0.18 : 0.14) + t * 0.12)
                    HostedLiquidGlassBackground(
                        style: .clear,
                        tintColor: palette.opticalGlassTintColor(isDark: isDark).withAlphaComponent(tintAlpha),
                        cornerRadius: effectiveNativeRadius,
                        isInteractive: interactiveGlass
                    ) {
                        Color.clear.allowsHitTesting(false)
                    }
                } else {
                    let t = max(0.0, min(1.0, (opacityLevel - 0.36) / 0.49))
                    let topAlpha = (isDark ? 0.20 : 0.24) + t * (isDark ? 0.30 : 0.34)
                    let bottomAlpha = max(0.12, topAlpha - (isDark ? 0.08 : 0.10))

                    HostedLiquidGlassBackground(
                        style: .regular,
                        tintColor: nil,
                        cornerRadius: effectiveNativeRadius,
                        isInteractive: interactiveGlass
                    ) {
                        ZStack {
                            LinearGradient(
                                colors: [
                                    palette.luminousGlazeColor(isDark: isDark).opacity(topAlpha),
                                    palette.luminousGlazeColor(isDark: isDark).opacity(bottomAlpha)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )

                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.05 : 0.16),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.26)
                            )
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    private var legacyFrostedGlassBody: some View {
        ZStack {
            VisualEffectBackground(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                state: .active
            )

            LinearGradient(
                colors: [
                    palette.tintColor(isDark: isDark).opacity(opacityLevel),
                    palette.tintColor(isDark: isDark).opacity(max(0.18, opacityLevel - 0.10))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            cardShape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.26 : 0.85),
                            Color.white.opacity(isDark ? 0.08 : 0.30)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )

            if showLightOuterHairline && !isDark {
                cardShape
                    .strokeBorder(Color.black.opacity(0.085), lineWidth: 0.75)
            }
        }
        .clipShape(cardShape)
    }
}

/// 自研原生鼠标事件追踪拖动热区：
/// 1) 直接使用 setFrameOrigin 移动窗口，彻底绕开 macOS WindowServer 半屏分屏劫持
/// 2) 严格区分拖动 / 单击 / 双击
/// 3) 悬停显示抓手光标，按下即跟手拖动（支持非激活窗口首击直拖）
struct WindowDragArea: NSViewRepresentable {
    var showHandCursor: Bool = true
    var onDragBegan: (() -> Void)? = nil
    var onDragMoved: ((NSPoint) -> Void)? = nil
    var onDragEnded: ((NSPoint) -> Void)? = nil
    var onClicked: (() -> Void)? = nil
    var onDoubleClicked: (() -> Void)? = nil

    func makeNSView(context: Context) -> DragNSView {
        let view = DragNSView()
        applyCallbacks(to: view)
        return view
    }

    func updateNSView(_ nsView: DragNSView, context: Context) {
        applyCallbacks(to: nsView)
    }

    private func applyCallbacks(to view: DragNSView) {
        view.showHandCursor = showHandCursor
        view.onDragBegan = onDragBegan
        view.onDragMoved = onDragMoved
        view.onDragEnded = onDragEnded
        view.onClicked = onClicked
        view.onDoubleClicked = onDoubleClicked
    }

    final class DragNSView: NSView {
        var showHandCursor: Bool = true
        var onDragBegan: (() -> Void)?
        var onDragMoved: ((NSPoint) -> Void)?
        var onDragEnded: ((NSPoint) -> Void)?
        var onClicked: (() -> Void)?
        var onDoubleClicked: (() -> Void)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            if showHandCursor {
                addCursorRect(bounds, cursor: .openHand)
            }
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else {
                super.mouseDown(with: event)
                return
            }

            if event.clickCount == 2, let onDoubleClicked {
                onDoubleClicked()
                return
            }

            let startMouse = NSEvent.mouseLocation
            let startOrigin = window.frame.origin
            var didMove = false
            var latestMouse = startMouse

            if showHandCursor {
                NSCursor.closedHand.push()
            }
            onDragBegan?()

            while true {
                guard let nextEvent = window.nextEvent(
                    matching: [.leftMouseDragged, .leftMouseUp],
                    until: .distantFuture,
                    inMode: .eventTracking,
                    dequeue: true
                ) else {
                    break
                }

                latestMouse = NSEvent.mouseLocation
                let dx = latestMouse.x - startMouse.x
                let dy = latestMouse.y - startMouse.y

                if !didMove && hypot(dx, dy) > 3.0 {
                    didMove = true
                }

                if didMove {
                    let nextOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
                    window.setFrameOrigin(nextOrigin)
                    onDragMoved?(latestMouse)
                }

                if nextEvent.type == .leftMouseUp {
                    break
                }
            }

            if showHandCursor {
                NSCursor.pop()
            }

            if didMove {
                onDragEnded?(latestMouse)
            } else {
                onClicked?()
            }
        }
    }
}

/// 根据设置同步整个 App 的日夜外观
@MainActor
enum AppearanceHelper {
    static func apply(_ mode: AppAppearanceMode) {
        switch mode {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
