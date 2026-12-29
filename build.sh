#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MorandiNotes"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
BUILD_TMP="$ROOT_DIR/.build_tmp"
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"

echo "🧹 清理旧构建产物..."
rm -rf "$APP_BUNDLE" "$BUILD_TMP"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$ICONSET_DIR"

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    echo "🎨 使用自定义莫兰迪应用图标 (Resources/AppIcon.icns)..."
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
else
    echo "🎨 生成莫兰迪风格应用图标..."
cat > "$BUILD_TMP/gen_icon.swift" << 'EOF'
import AppKit

func renderIcon(size: Int, outPath: String) {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()

    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = s * 0.22

    // 莫兰迪雾霭蓝+燕麦奶油渐变卡片背景
    let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.72, green: 0.80, blue: 0.85, alpha: 1.0),
        NSColor(calibratedRed: 0.88, green: 0.83, blue: 0.80, alpha: 1.0)
    ])!
    gradient.draw(in: path, angle: -45)

    // 高光描边
    NSColor.white.withAlphaComponent(0.65).setStroke()
    path.lineWidth = max(1, s * 0.018)
    path.stroke()

    // 几条优雅的手记横线
    NSColor(calibratedRed: 0.25, green: 0.27, blue: 0.30, alpha: 0.45).setFill()
    let lineX = cardRect.minX + cardRect.width * 0.18
    let lineW = cardRect.width * 0.56
    for i in 0..<3 {
        let y = cardRect.maxY - cardRect.height * (0.34 + CGFloat(i) * 0.16)
        let w = (i == 2) ? lineW * 0.65 : lineW
        let lineRect = NSRect(x: lineX, y: y, width: w, height: max(2, s * 0.045))
        NSBezierPath(roundedRect: lineRect, xRadius: lineRect.height / 2, yRadius: lineRect.height / 2).fill()
    }

    // 右下角干枯玫瑰色语音胶囊小圆标
    let badgeSize = s * 0.28
    let badgeRect = NSRect(
        x: cardRect.maxX - badgeSize * 0.92,
        y: cardRect.minY - badgeSize * 0.06,
        width: badgeSize,
        height: badgeSize
    )
    let badgePath = NSBezierPath(ovalIn: badgeRect)
    NSColor(calibratedRed: 0.78, green: 0.54, blue: 0.56, alpha: 1.0).setFill()
    badgePath.fill()
    NSColor.white.withAlphaComponent(0.85).setStroke()
    badgePath.lineWidth = max(1, s * 0.016)
    badgePath.stroke()

    image.unlockFocus()

    if let tiff = image.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: outPath))
    }
}

let args = CommandLine.arguments
let outDir = args[1]
let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]
for (sz, name) in specs {
    renderIcon(size: sz, outPath: "\(outDir)/\(name)")
}
EOF

swift "$BUILD_TMP/gen_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "🔨 编译 Swift 原生可执行文件..."
ARCH="$(uname -m)"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [ ! -d "$SDK_PATH" ]; then
    SDK_PATH="$(xcrun --show-sdk-path)"
fi
echo "   使用 SDK：$SDK_PATH"

swiftc \
    -O \
    -sdk "$SDK_PATH" \
    -target "${ARCH}-apple-macosx14.0" \
    -framework AppKit \
    -framework SwiftUI \
    -framework AVFoundation \
    -framework NaturalLanguage \
    -framework Speech \
    -framework Carbon \
    -framework ApplicationServices \
    -framework Security \
    "$ROOT_DIR/Sources/"*.swift \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    SIGN_ID="$CODESIGN_IDENTITY"
else
    AUTO_LOCAL_CERT="$(security find-identity -p codesigning 2>/dev/null | sed -n 's/.*"\(.*LocalDev.*\)".*/\1/p' | head -n 1 || true)"
    SIGN_ID="${AUTO_LOCAL_CERT:--}"
fi
if [ "$SIGN_ID" = "-" ]; then
    echo "📦 组装 App Bundle 与本地免费自签名（临时签名 -）..."
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    echo "📦 组装 App Bundle 并使用本地开发证书签名（${SIGN_ID}）..."
    codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"
fi

rm -rf "$BUILD_TMP"
echo "✅ 构建成功：$APP_BUNDLE"
