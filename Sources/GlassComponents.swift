import SwiftUI
import AppKit

/// macOS 原生实时磨砂毛玻璃背景封装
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

/// 莫兰迪磨砂玻璃卡片背景（支持完整圆角与贴边圆方形）
struct MorandiGlassBackground: View {
    let palette: MorandiPalette
    let opacityLevel: Double
    var cornerRadius: CGFloat = 18
    var dockedTabEdge: DockEdge = .none
    var useCircularCornerStyle: Bool = false
    var showLightOuterHairline: Bool = false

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
                bottomTrailingRadius: 11,
                topTrailingRadius: 11,
                style: .continuous
            )
        case .right:
            return UnevenRoundedRectangle(
                topLeadingRadius: 11,
                bottomLeadingRadius: 11,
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

    var body: some View {
        ZStack {
            VisualEffectBackground(
                material: isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                state: .active
            )

            // 莫兰迪柔光渐变层
            LinearGradient(
                colors: [
                    palette.tintColor(isDark: isDark).opacity(opacityLevel),
                    palette.tintColor(isDark: isDark).opacity(max(0.18, opacityLevel - 0.10))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 极细腻玻璃内高光边框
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

            // 浅色底下的轻柔外轮廓细线（对齐 Vellum 玻璃描边，关掉系统重阴影后依然清晰通透）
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
