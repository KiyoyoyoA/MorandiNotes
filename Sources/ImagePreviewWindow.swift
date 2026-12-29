import AppKit
import SwiftUI

/// 便签附件大图预览浮窗（支持 Esc 关闭、一键拷贝图片、用系统预览打开）
@MainActor
final class ImagePreviewWindowController: NSObject, NSWindowDelegate {
    static let shared = ImagePreviewWindowController()

    private var panel: PreviewPanel?

    private final class PreviewPanel: NSPanel {
        var onEscape: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func cancelOperation(_ sender: Any?) {
            onEscape?()
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { // Escape
                onEscape?()
                return
            }
            super.keyDown(with: event)
        }
    }

    func show(attachment: NoteImageAttachment, palette: MorandiPalette) {
        guard let nsImage = NoteImageStore.shared.loadImage(for: attachment) else { return }
        let fileURL = NoteImageStore.shared.fileURL(for: attachment)

        panel?.close()

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = screenFrame.width * 0.74
        let maxH = screenFrame.height * 0.74
        let imgSize = nsImage.size
        let safeW = max(imgSize.width, 320)
        let safeH = max(imgSize.height, 220)
        let scale = min(1.0, min(maxW / safeW, (maxH - 48) / safeH))
        let winW = max(360, ceil(safeW * scale) + 28)
        let winH = max(260, ceil(safeH * scale) + 64)

        let rect = NSRect(
            x: screenFrame.midX - winW / 2,
            y: screenFrame.midY - winH / 2,
            width: winW,
            height: winH
        )

        let p = PreviewPanel(
            contentRect: rect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        if #available(macOS 26.0, *) {
            p.hasShadow = false
        } else {
            p.hasShadow = true
        }
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.minSize = NSSize(width: 320, height: 240)
        p.onEscape = { [weak self] in
            self?.close()
        }

        let view = ImagePreviewContentView(
            image: nsImage,
            title: attachment.label,
            fileURL: fileURL,
            palette: palette,
            onClose: { [weak self] in
                self?.close()
            }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: rect.size)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting

        self.panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

private struct ImagePreviewContentView: View {
    let image: NSImage
    let title: String
    let fileURL: URL
    let palette: MorandiPalette
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let primaryText = palette.textColor(isDark: isDark)
        let secondaryText = palette.secondaryTextColor(isDark: isDark)
        let accent = palette.accentColor(isDark: isDark)

        ZStack {
            MorandiGlassBackground(
                palette: palette,
                opacityLevel: isDark ? 0.56 : 0.58,
                cornerRadius: 22,
                showLightOuterHairline: true,
                preset: .noteLuminous
            )

            VStack(spacing: 0) {
                // 可拖动顶部工具栏
                ZStack {
                    WindowDragArea(showHandCursor: true)
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(accent)
                            Text(title)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(primaryText)
                                .lineLimit(1)
                            Spacer()
                        }
                        .allowsHitTesting(false)

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.writeObjects([image])
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copied = false
                            }
                        } label: {
                            Text(copied ? "已拷贝 ✓" : "拷贝图片")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(accent.opacity(0.14)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            NSWorkspace.shared.open(fileURL)
                        } label: {
                            Text("系统预览")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(secondaryText)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(primaryText.opacity(0.08)))
                        }
                        .buttonStyle(.plain)

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(secondaryText)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(primaryText.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("关闭预览 (Esc)")
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: 44)

                // 图片展示区（同心圆角 22pt - 10pt = 12pt）
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .padding(.top, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
