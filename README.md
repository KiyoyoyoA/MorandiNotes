![MorandiNotes · 轻悬在桌面的莫兰迪液态玻璃手记](docs/morandinotes.svg)

<p align="center">
  <strong>给桌面留几张温柔透光的莫兰迪手记。</strong><br/>
  随手记一段待办，把便签推到屏幕边缘收成小耳朵，开口说句话留住灵感，或在菜单栏里顺手译一段外文。<br/>
  <sub>Native Morandi Liquid Glass sticky notes, voice flash capsule, quick translator &amp; plain-text clipboard for macOS.</sub>
</p>

<p align="center">
  <a href="https://github.com/KiyoyoyoA/MorandiNotes/releases/download/v1.2.0/MorandiNotes-1.2.0-universal.dmg"><b>↓ 下载 MorandiNotes 1.2.0 · DMG</b></a>
  &nbsp; · &nbsp; <a href="#install">安装指南</a>
  &nbsp; · &nbsp; <a href="https://github.com/KiyoyoyoA/MorandiNotes/releases/tag/v1.2.0">发行说明</a>
  &nbsp; · &nbsp; <a href="LICENSE">MIT License</a><br/>
  <sub>macOS 14+（macOS 26+ 支持原生 Liquid Glass）　·　Apple Silicon 与 Intel　·　原生 Swift / SwiftUI　·　无第三方运行依赖</sub>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/showcase-dark.png">
  <img src="docs/showcase-light.png" alt="MorandiNotes 便签、贴边小耳朵、闪念胶囊与菜单栏速译剪贴板实拍" width="100%">
</picture>

## 一套轻工具，从随手记到顺手译

| 想做什么 | 试试这样用 |
| --- | --- |
| **记几条待办或贴张截图** | 选一块莫兰迪色，直接敲字、`⌘V` 贴图，或一键切到 Markdown 勾选清单；正文里的网址自动生成底部直达按钮。 |
| **暂时不用，不想占桌面** | 拖到屏幕左/右边缘松手，便签会收成一枚靠屏平直、朝外圆角的液态玻璃小耳朵；鼠标移上去看标题，点开就能接着写。 |
| **突然想到一句话** | 轻点或长按底部纯透闪念胶囊的麦克风（或按 `⌥Space`），说完自动转文字存成便签；平时可以收成一颗 `48×48` 纯玻璃圆球。 |
| **随手翻译或翻找刚复制的话** | 左键点开菜单栏「速译」，`⌘↩` 立刻分段翻译并支持原生朗读；下方紧跟着可搜索、可置顶、可点击直贴的纯文字剪贴板历史。 |

## 莫兰迪色系、贴边小耳朵与闪念胶囊

在 macOS 26 及以上系统调用原生 `NSGlassEffectView` 液态玻璃，通透度滑块可在「清透琉璃 ⇄ 柔光玻璃 ⇄ 奶雾质感」之间顺滑过渡；老版本 macOS 14–15 自动回退原生磨砂毛玻璃。

| 六套低饱和度莫兰迪液态玻璃 | 左右边缘方尾圆头吸附小耳朵 | 清透闪念胶囊与 `48×48` 纯圆球 |
| :---: | :---: | :---: |
| <img src="docs/feature-palettes.png" width="275" alt="六套莫兰迪配色" /> | <img src="docs/feature-dock.png" width="275" alt="左右边缘吸附小耳朵" /> | <img src="docs/feature-capsule.png" width="275" alt="闪念胶囊展开与收起形态" /> |

---

<a id="install"></a>
## 安装

1. 从 [GitHub Releases](https://github.com/KiyoyoyoA/MorandiNotes/releases/tag/v1.2.0) 下载 `MorandiNotes-1.2.0-universal.dmg`。直接安装无需 Xcode。
2. 打开磁盘映像，沿着玫瑰色箭头把 **MorandiNotes** 拖进 **应用程序** 文件夹，推出磁盘映像后启动。
3. 语音记录时按需授予「麦克风」与「语音识别」权限；若在剪贴板开启「默认粘贴」功能，再按提示授予「辅助功能」权限即可。

> [!IMPORTANT]
> 本版采用临时签名（ad hoc），未经 Apple Developer ID 签名和公证，macOS 可能拦截首次打开。请先核对下载来源与 SHA-256 校验值，参阅 [Apple 安全提示](https://support.apple.com/zh-cn/102445)，或在拖入应用程序后在终端执行 `xattr -cr /Applications/MorandiNotes.app` 解除隔离；也可以从下方源码直接编译。

<details>
<summary>如何核对下载文件的 SHA-256？</summary>

把同一版本的 DMG 和 `SHA256SUMS.txt` 放在下载文件夹，打开终端执行：

```bash
cd ~/Downloads
shasum -a 256 -c SHA256SUMS.txt
```

看到文件名后显示 `OK` 即表示校验一致。校验失败请勿安装。

</details>

---

## 功能手册

### 1. 莫兰迪六色 × 原生 Liquid Glass 液态玻璃
- 内置 **燕麦奶霜、雾霭灰蓝、干枯玫瑰、鼠尾草绿、焦糖奶咖、烟雨暮紫** 六套低饱和莫兰迪配色，针对浅色与深色模式分别校准文字与强调色对比度。
- 在 macOS 26+ 上调用系统原生 `NSGlassEffectView`（旧版 macOS 14–15 自动回退 `NSVisualEffectView`）：单层原生光学边缘无重影、严格同心圆角（外框 `22pt` / 内部卡片 `12pt`），拖动「玻璃通透度」滑块可在 `.clear` 彩色琉璃与 `.regular` 柔光玻璃之间自由切换。
- 默认跟随系统日夜外观切换，也可在菜单栏手动固定为「始终浅色」或「始终深色」。

### 2. 置顶悬浮 × 左右边缘方尾圆头吸附
- 点击顶栏图钉可切换跨空间置顶悬浮；按住顶栏空白处或标题自由拖动，双击标题即可改名。
- **左右边缘吸附**：把便签拖至屏幕左/右外侧边缘松手，自动收起为 `28×44` 的液态玻璃小耳朵——靠屏幕一侧为平直方边紧贴屏沿，朝向桌面一侧保留饱满圆角。
- **三段顺手交互**：悬停横向滑出便签标题（按标题字长自动伸缩）；单击展开完整便签，鼠标移开自动收回；按住小耳朵往桌面中间一拖即可恢复自由悬浮。

### 3. 清透闪念胶囊（原生语音转文字）
- 桌面底部常驻纯透液态玻璃药丸，基于系统 `AVAudioEngine` 与 `SFSpeechRecognizer` 实时转写，无需额外 API 费用：
  - **轻点麦克风**开始录音，再点完成存入；或 **长按超过 0.28 秒说话，松手即存**。
  - **零抖动收起**：可收起为 `48×48` 纯玻璃圆球，保留轻点/长按录音与拖拽挪位，悬停微探展开箭头或右键随时展开。
  - 全局快捷键 `⌥Space`（若被其他软件占用自动退避为 `⌃⌥Space`）随时呼出录音；每张便签右下角也自带语音按钮，可直接语音追加正文或待办项。

### 4. Markdown 待办清单、图片附件与网址直达
- **交互清单模式**：一键在 Markdown 原文与勾选框清单之间切换，支持 `- [ ]` / `- [x]` 语法、点击勾选、回车自动续行、进度计数与一键清理已完成项。
- **贴图与独立预览**：支持 `⌘V` 粘贴剪贴板截图、拖入本地图片或点右下角选图贴入便签缩略图条，单击弹出液态玻璃大图预览窗（`Esc` 关闭、支持一键拷贝或交系统预览打开）。
- **网址直达**：自动提取正文中的链接与相邻说明文字，在底部生成快捷直达胶囊一键打开浏览器。

### 5. 菜单栏速译 × 可选 AI 翻译 × 纯文字剪贴板
- **状态栏液态玻璃面板**：左键点开速译与剪贴板浮窗（右键呼出完整设置菜单），顶栏集成 **图钉固定**（固定后不自动收起且可自由拖动）、**闪念胶囊显隐开关** 与新建便签入口。
- **14 种语言速译 & 原生语音朗读**：支持简中、繁中、英、日、韩、法、德、西、俄、葡、意、阿、泰、越互译，支持**长文本按段落无损分段翻译**与展开/收起阅读，`⌘↩` 快捷翻译，原文与译文均支持系统原生 TTS 一键朗读。
- **免费线路 + 通用 AI 接口双轨**：
  - 开箱即用内置无 Cookie 多端点免费在线翻译；
  - 在 `···` 菜单进入「AI 翻译设置」，支持 **Google Gemini / DeepSeek / OpenRouter / 自定义** OpenAI 兼容接口与连通性测试，开启后优先走 AI 翻译，异常时可按开关自动切回免费在线；所有 API Key 按厂商独立存入 macOS 系统钥匙串。
- **纯文字剪贴板历史 & 默认粘贴**：仅记录纯文本并标注来源应用角标、相对时间与字数，支持即时搜索、置顶保护、自定义保留条数（`30 / 50 / 80 / 150 / 300` 条）以及悬停一键翻译或存为便签；开启「默认粘贴」并授予辅助功能权限后，点选任意历史条目即可自动切回原窗口并粘贴至光标处。

---

## 从源码构建

### 环境要求
- macOS 14.0（Sonoma）及以上，支持 Apple Silicon 与 Intel；macOS 26+ 可获得完整原生 Liquid Glass 材质。
- Xcode Command Line Tools（`xcode-select --install`）。无需付费 Apple Developer 账号，无第三方依赖。

### 编译与运行

```bash
git clone https://github.com/KiyoyoyoA/MorandiNotes.git
cd MorandiNotes

# 编译生成 ./MorandiNotes.app
./build.sh
open ./MorandiNotes.app
```

> [!TIP]
> `build.sh` 会优先选用本机钥匙串里的 `*LocalDev*` 本地签名证书，找不到时自动回退临时签名（`-`）。若希望后续更新免于重复授予辅助功能或钥匙串权限，可在「钥匙串访问」创建本地代码签名证书并通过环境变量指定：
> ```bash
> CODESIGN_IDENTITY="YourLocalCert" ./build.sh
> ```

---

## 数据与隐私

- **纯本地存储**：便签内容、图片附件、偏好设置与纯文字剪贴板历史（`clipboard.json`）全部保存在本机 `~/Library/Application Support/MorandiNotes/`，无统计埋点、无后台上传。
- **按需联网与钥匙串隔离**：仅在主动点击「翻译」或「测试连接」时请求免费翻译端点或你自行配置的 OpenAI 兼容接口；API Key 仅存于本机 macOS 系统钥匙串（`com.local.MorandiNotes.translation-api-key`），绝不写入 `settings.json`。
- **单实例守护与最小权限**：应用通过本地文件锁（`flock`）防止重复多开；仅在启用语音输入时请求麦克风与语音识别权限，仅在启用「默认粘贴」时请求辅助功能权限。

---

## 目录结构

```text
MorandiNotes/
├── Sources/
│   ├── main.swift                   # 单实例锁、菜单栏入口与全局快捷键
│   ├── Models.swift                 # 莫兰迪六色校准、便签数据与 Markdown 清单解析
│   ├── GlassComponents.swift        # 原生 NSGlassEffectView 液态玻璃、贴边裁切与拖动热区
│   ├── StickyNoteView.swift         # 便签正文、清单交互、贴图条与色板弹窗
│   ├── EdgeDockWindow.swift         # 无边框面板管理与左右边缘吸附状态机
│   ├── FlashCapsuleView.swift       # 清透闪念胶囊药丸、48×48 纯圆球与实时声波转写
│   ├── StatusPopoverView.swift      # 菜单栏速译、原生朗读与剪贴板历史浮窗
│   ├── TranslationService.swift     # 免费多端点分段翻译与 OpenAI 兼容 AI 翻译引擎
│   ├── TranslationSettings.swift    # AI 翻译配置模型与系统钥匙串存取
│   ├── TranslationSettingsView.swift# AI 翻译设置浮动面板
│   ├── ClipboardManager.swift       # 纯文字剪贴板监听与自动粘贴助手
│   ├── ImagePreviewWindow.swift     # 便签图片高清预览浮窗
│   └── SpeechManager.swift          # 原生语音转写引擎与实时声波采样
├── Resources/
│   ├── Info.plist                   # 应用清单与系统权限说明
│   ├── AppIcon.icns                 # macOS 应用图标
│   └── AppIcon.png                  # 高清图标源图
├── docs/                            # 首页横幅与浅色/深色实机展示图
├── build.sh                         # 一键编译、打包与签名脚本
├── LICENSE                          # MIT License
└── README.md
```

---

## License

[MIT License](./LICENSE)
