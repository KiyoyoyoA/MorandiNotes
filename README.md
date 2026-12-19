<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="MorandiNotes App Icon" />
</p>

<h1 align="center">MorandiNotes · 莫兰迪磨砂便签 &amp; 闪念胶囊</h1>

> A lightweight, native macOS sticky notes, voice flash-capsule, quick translator & plain-text clipboard app crafted with Swift & SwiftUI — featuring Morandi palettes, real-time frosted glass, auto light/dark mode, smart left/right edge docking, interactive Markdown checklists, image attachments, instant voice-to-text, and a menu-bar quick-translate & clipboard panel.

一款纯原生、零第三方依赖、完全本地运行的 macOS **莫兰迪色系磨砂便签、语音闪念胶囊与菜单栏速译剪贴板** 应用。无需付费苹果开发者账号即可在本地自由编译与永久运行。

---

## 核心特性

### 1. 莫兰迪色系 × 原生实时磨砂毛玻璃
- 内置 **6 套低饱和度莫兰迪配色**：燕麦奶霜、雾霭灰蓝、干枯玫瑰、鼠尾草绿、焦糖奶咖、烟雨暮紫。
- 基于 macOS 原生 `NSVisualEffectView` 实现桌面壁纸与底层窗口的实时磨砂渗透，支持滑块自由调节通透度与字号。

### 2. 日夜模式自动随行
- 默认跟随系统外观（Light / Dark）自动切换磨砂材质、莫兰迪底色与文字对比度。
- 支持在顶部菜单栏或闪念胶囊设置中手动固定「始终浅色 / 始终深色」。

### 3. 可置顶悬浮 × 左右边缘圆方形自动吸附
- 点击右上角图钉按钮可切换置顶悬浮（支持跨桌面空间与全屏应用悬浮）。
- **左右两侧边缘吸附**：按住顶部标题栏拖至屏幕左/右边缘松手，便签自动收起为一枚贴边的 **莫兰迪磨砂圆方形 + 竖条指示**。
- **两段式悬停交互**：
  - 鼠标悬停在圆方形上，横向平滑浮现**便签标题**（宽度随标题字长自动伸缩）；
  - 点击圆方形或标题条，展开完整便签（鼠标移开后自动收回）；
  - 按住圆方形往桌面中间一拖，立即取消吸附恢复自由悬浮。

### 4. 闪念胶囊（原生语音转文字）
- 桌面底部常驻 **闪念胶囊** 悬浮药丸，基于系统 `AVAudioEngine` + `SFSpeechRecognizer` 实时转写语音（零 API 费用）：
  - **轻点麦克风**开始录音、再点完成存入；或 **长按超过 0.48 秒说话，松手即存**。
  - 支持全局快捷键 `⌥Space`（如已被占用自动退避为 `⌃⌥Space`）随时随地呼出记录。
  - 每张便签右下角也自带「语音记」按钮，可直接语音追加文字或待办项。

### 5. Markdown 待办清单、贴图与网址直达
- **交互式 Markdown 清单**：一键切换原文与勾选框视图，支持标准 `- [ ]` / `- [x]` 语法、点击勾选、回车自动续行、完成进度统计与一键清理已完成项。
- **图片粘贴与拖拽显示**：支持 `⌘V` 直接粘贴截图、拖拽本地图片或选图贴入便签底部缩略图条，点击可弹出独立高清预览窗（`Esc` 关闭）。
- **网址一键直达**：自动识别正文链接与相邻说明文字，在底部生成直达按钮一键打开浏览器。

### 6. 菜单栏磨砂速译 & 纯文字剪贴板
- **状态栏磨砂面板**：左键点击菜单栏图标呼出莫兰迪磨砂面板（右键保留完整功能菜单），顶栏集成 **图钉固定**（固定后点击外部或 `Esc` 不收起，且可按住顶栏自由拖动）、**闪念胶囊显隐开关** 与新建便签入口。
- **14 种常用语言免费速译 & 原生发音**：支持简体中文、繁体中文、英语、日语、韩语、法语、德语、西班牙语、俄语、葡萄牙语、意大利语、阿拉伯语、泰语、越南语自由互译，默认「自动识别 → 跟随本机系统语言」，并在自动模式下智能防同语种无意义互翻；内置免费在线主/备线路（无需 API Key），支持 `⌘↩` 快捷翻译、原文/译文一键原生语音朗读（自动识别语种，单词与整句均可发声）、复制译文与一键存为莫兰迪便签。
- **纯文字剪贴板历史**：自动过滤文件与图片仅保留纯文本，记录来源 App 图标角标、相对时间与字符数，支持实时搜索、置顶保护、在 `⋯` 菜单中自定义保留条数（`30 / 50 / 80 / 150 / 300` 条），以及卡片底部悬停操作栏一键翻译、存便签、置顶或删除（绝不遮挡正文）。

---

## 快速开始

### 方式一：直接下载运行（推荐）
前往本仓库右侧 **[Releases](../../releases)** 下载最新打包好的 `MorandiNotes-v1.1.0-macOS.zip`，解压后把 `MorandiNotes.app` 拖入「应用程序」文件夹即可使用（**无需苹果开发者账号**）。

> [!NOTE]
> **首次打开若被 macOS 拦截怎么办？**
> 本项目为免费个人开源软件，尚未购买苹果年度开发者公证。部分新版 macOS 会对浏览器下载的免费自签名应用提示**“无法验证开发者”**或误报**“已损坏，无法打开”**。
>
> 拖入「应用程序」文件夹后，只需打开「终端（Terminal）」复制运行下面这行命令解除下载隔离标记，之后即可永久正常使用：
> ```bash
> xattr -cr /Applications/MorandiNotes.app
> ```
> 若不愿执行命令，也可以直接使用下面的**方式二（本地源码编译）**，本机编译的应用无下载隔离标记，双击直接打开。

### 方式二：源码一键编译打包

环境要求：macOS 14.0+，已安装 Xcode 或 Apple Command Line Tools (`xcode-select --install`)。

```bash
git clone https://github.com/KiyoyoyoA/MorandiNotes.git
cd MorandiNotes
./build.sh
open ./MorandiNotes.app
```

`build.sh` 会自动生成应用图标、编译所有 Swift 原生代码并完成本地免费 ad-hoc 签名。

---

## 数据与隐私

- **100% 本地存储**：所有便签内容、图片附件、偏好设置与纯文字剪贴板历史（`clipboard.json`）均保存在本机 `~/Library/Application Support/MorandiNotes/`，无任何后台遥测或静默上传。
- **按需在线翻译**：仅在您主动触发「翻译」时，才会将待翻译的文本发送至免费在线翻译接口（Google 翻译 / MyMemory 兜底），其余时间完全离线运行。
- **权限说明**：仅在您主动使用语音记录时向系统申请「麦克风」与「语音识别」权限。

---

## License

[MIT License](./LICENSE)
