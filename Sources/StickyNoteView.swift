import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 单张莫兰迪磨砂便签视图（含原生平滑拖动条、边缘吸附把手、Markdown 交互清单勾选框、色系调节、置顶、语音追加）
struct StickyNoteView: View {
    let noteID: UUID
    @ObservedObject var store: NotesStore
    @ObservedObject var windowState: NoteWindowState
    var onTogglePin: (Bool) -> Void
    var onUndockRequested: () -> Void
    var onTuckRequested: () -> Void
    var onDragBegan: (() -> Void)? = nil
    var onDragMoved: ((NSPoint) -> Void)? = nil
    var onDragEnded: ((NSPoint) -> Void)? = nil
    var onClicked: (() -> Void)? = nil

    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isBodyFocused: Bool
    @FocusState private var isTitleFocused: Bool
    @FocusState private var focusedTaskLineID: Int?
    @FocusState private var isNewTaskFocused: Bool

    @State private var showStylePopover = false
    @State private var showDeleteConfirm = false
    @State private var isEditingTitle = false
    @State private var isHoveringCard = false
    @State private var isDropTargeted = false
    @State private var hoveredImageID: UUID?
    @State private var hoveredLineID: Int?
    @State private var newTaskDraft: String = ""

    private var isDark: Bool { colorScheme == .dark }

    private var noteBinding: Binding<StickyNote>? {
        guard store.notes.contains(where: { $0.id == noteID }) else { return nil }
        return Binding(
            get: {
                if let i = store.notes.firstIndex(where: { $0.id == noteID }) {
                    return store.notes[i]
                }
                return StickyNote()
            },
            set: { newValue in
                store.updateNote(newValue)
            }
        )
    }

    private var currentNote: StickyNote? {
        store.notes.first(where: { $0.id == noteID })
    }

    private var isRecordingForThisNote: Bool {
        speech.isRecording && speech.currentTarget == .note(noteID)
    }

    var body: some View {
        if let note = currentNote, let binding = noteBinding {
            ZStack {
                MorandiGlassBackground(
                    palette: note.palette,
                    opacityLevel: note.opacityLevel,
                    cornerRadius: 22,
                    dockedTabEdge: windowState.isCompactTab ? windowState.dockedEdge : .none,
                    showLightOuterHairline: true,
                    preset: windowState.isCompactTab ? .controlCapsule : .noteLuminous,
                    interactiveGlass: windowState.isCompactTab
                )

                // 底层原生拖动与点击分离热区
                WindowDragArea(
                    showHandCursor: windowState.isCompactTab,
                    onDragBegan: onDragBegan,
                    onDragMoved: onDragMoved,
                    onDragEnded: onDragEnded,
                    onClicked: onClicked
                )

                if windowState.isCompactTab && (windowState.dockedEdge == .left || windowState.dockedEdge == .right) {
                    dockedRoundedTabView(note: note)
                        .transition(.opacity)
                } else {
                    expandedNoteContent(note: note, binding: binding)
                        .transition(.opacity)
                }

                // 拖入图片时的液态玻璃虚线高亮提示层（严格同心圆角 22pt -> 15pt）
                if isDropTargeted && !windowState.isCompactTab {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(note.palette.luminousGlazeColor(isDark: isDark).opacity(0.76))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(
                                    note.palette.accentColor(isDark: isDark),
                                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                                )
                                .padding(7)
                        )
                        .overlay(
                            VStack(spacing: 6) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 26, weight: .medium))
                                    .foregroundStyle(note.palette.accentColor(isDark: isDark))
                                Text("松手将图片贴入便签")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(note.palette.textColor(isDark: isDark))
                            }
                        )
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .onDrop(of: [.fileURL, .image, .png, .tiff], isTargeted: $isDropTargeted) { providers in
                handleImageDrop(providers: providers, noteID: note.id)
            }
            .animation(.easeOut(duration: 0.18), value: windowState.displayState)
            .onHover { hovering in
                isHoveringCard = hovering
            }
            .onChange(of: isBodyFocused) { _, _ in syncEditingState() }
            .onChange(of: isTitleFocused) { _, focused in
                if !focused {
                    isEditingTitle = false
                }
                syncEditingState()
            }
            .onChange(of: focusedTaskLineID) { _, _ in syncEditingState() }
            .onChange(of: isNewTaskFocused) { _, _ in syncEditingState() }
            .onChange(of: showStylePopover) { _, _ in
                windowState.isPopoverOpen = showStylePopover || showDeleteConfirm
            }
            .onChange(of: showDeleteConfirm) { _, _ in
                windowState.isPopoverOpen = showStylePopover || showDeleteConfirm
            }
        } else {
            Color.clear
        }
    }

    private func syncEditingState() {
        let editing = isBodyFocused || isTitleFocused || focusedTaskLineID != nil || isNewTaskFocused
        if editing {
            store.activeEditingNoteID = noteID
        } else if store.activeEditingNoteID == noteID {
            store.activeEditingNoteID = nil
        }
    }

    // MARK: - 左右边缘收起后的圆方形小耳朵（常态竖条，悬停浮现标题）

    @ViewBuilder
    private func dockedRoundedTabView(note: StickyNote) -> some View {
        let accent = note.palette.accentColor(isDark: isDark)
        let primaryText = note.palette.textColor(isDark: isDark)
        let isPeeking = windowState.displayState == .peekingTitle
        let previewTitle = displayTitleForTab(note)

        let verticalBar = Capsule()
            .fill(accent)
            .frame(width: 4, height: 20)
            .shadow(color: accent.opacity(0.35), radius: 2)

        Group {
            if isPeeking {
                if windowState.dockedEdge == .left {
                    HStack(spacing: 8) {
                        verticalBar
                        Text(previewTitle)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.72))
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 10)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.72))
                        Spacer(minLength: 2)
                        Text(previewTitle)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)
                        verticalBar
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 11)
                }
            } else {
                ZStack {
                    verticalBar
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func displayTitleForTab(_ note: StickyNote) -> String {
        let trimmed = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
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

    // MARK: - 展开后的便签主体

    @ViewBuilder
    private func expandedNoteContent(note: StickyNote, binding: Binding<StickyNote>) -> some View {
        let primaryText = note.palette.textColor(isDark: isDark)
        let secondaryText = note.palette.secondaryTextColor(isDark: isDark)
        let accent = note.palette.accentColor(isDark: isDark)

        VStack(spacing: 0) {
            // 无缝融合顶栏（去掉旧版硬切色带与分割线，按住标题或空白处直接拖动，双击命名）
            ZStack {
                WindowDragArea(
                    showHandCursor: true,
                    onDragBegan: onDragBegan,
                    onDragMoved: onDragMoved,
                    onDragEnded: onDragEnded,
                    onClicked: onClicked,
                    onDoubleClicked: {
                        isEditingTitle = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isTitleFocused = true
                        }
                    }
                )

                HStack(spacing: 4) {
                    if isEditingTitle {
                        Circle()
                            .fill(note.palette.swatchColor)
                            .frame(width: 8.5, height: 8.5)
                            .overlay(
                                Circle().strokeBorder(Color.white.opacity(isDark ? 0.30 : 0.65), lineWidth: 0.7)
                            )
                        TextField("输入便签标题…", text: binding.title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, weight: .semibold, design: .default))
                            .foregroundStyle(primaryText)
                            .focused($isTitleFocused)
                            .onSubmit {
                                isEditingTitle = false
                                isTitleFocused = false
                            }
                        Spacer(minLength: 4)
                    } else {
                        // 左侧色点 + 标题 + 中间空白完全透传给底部 WindowDragArea，一抓即拖
                        HStack(spacing: 6) {
                            Circle()
                                .fill(note.palette.swatchColor)
                                .frame(width: 8.5, height: 8.5)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(isDark ? 0.30 : 0.65), lineWidth: 0.7)
                                )
                            Text(note.title.isEmpty ? "双击命名便签" : note.title)
                                .font(.system(size: 13.5, weight: .semibold, design: .default))
                                .foregroundStyle(note.title.isEmpty ? secondaryText.opacity(0.68) : primaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                    }

                    // 统一收纳为一枚紧凑轻透胶囊工具组（给左侧标题留足呼吸空间）
                    HStack(spacing: 0) {
                        // 切换 Markdown 待办清单视图 / 原文模式
                        headerIconButton(
                            systemName: note.isChecklistMode ? "doc.plaintext" : "checklist",
                            help: note.isChecklistMode ? "切回 Markdown 原文编辑" : "切换为待办清单勾选模式",
                            color: note.isChecklistMode ? accent : secondaryText
                        ) {
                            toggleChecklistMode(note: note)
                        }

                        // 新建便签
                        headerIconButton(
                            systemName: "plus",
                            help: "新建莫兰迪便签",
                            color: secondaryText
                        ) {
                            let newOrigin = NSPoint(x: note.frameX + 28, y: note.frameY - 28)
                            let created = store.createNote(near: newOrigin)
                            AppDelegate.shared?.openWindowForNote(created, makeKey: true)
                        }

                        // 样式与莫兰迪色板
                        headerIconButton(
                            systemName: "paintpalette",
                            help: "切换莫兰迪色系与玻璃通透度",
                            color: showStylePopover ? accent : secondaryText
                        ) {
                            showStylePopover.toggle()
                        }
                        .popover(isPresented: $showStylePopover, arrowEdge: .bottom) {
                            stylePopoverContent(note: note, binding: binding)
                        }

                        // 置顶悬浮按钮
                        headerIconButton(
                            systemName: note.isPinned ? "pin.fill" : "pin",
                            help: note.isPinned ? "已置顶悬浮（点击取消）" : "设为置顶悬浮",
                            color: note.isPinned ? accent : secondaryText
                        ) {
                            var updated = note
                            updated.isPinned.toggle()
                            store.updateNote(updated)
                            onTogglePin(updated.isPinned)
                        }

                        // 关闭 / 删除
                        headerIconButton(
                            systemName: "xmark",
                            help: "关闭删除便签",
                            color: secondaryText
                        ) {
                            if note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                note.images.isEmpty {
                                deleteThisNote()
                            } else {
                                showDeleteConfirm = true
                            }
                        }
                        .popover(isPresented: $showDeleteConfirm, arrowEdge: .bottom) {
                            VStack(spacing: 10) {
                                Text("删除这张便签？")
                                    .font(.system(size: 13, weight: .semibold))
                                HStack(spacing: 8) {
                                    Button("取消") { showDeleteConfirm = false }
                                        .buttonStyle(.bordered)
                                    Button("删除", role: .destructive) {
                                        showDeleteConfirm = false
                                        deleteThisNote()
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.red)
                                }
                            }
                            .padding(12)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.38))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(isDark ? 0.12 : 0.58), lineWidth: 0.6)
                    )
                    .opacity(isHoveringCard || showStylePopover || note.isPinned || note.isChecklistMode ? 1.0 : 0.72)
                }
                .padding(.horizontal, 12)
                .padding(.top, 11)
                .padding(.bottom, 5)
            }
            .frame(height: 44)

            // 正文区域：支持 Markdown 交互清单模式 & 原文编辑模式
            if note.isChecklistMode {
                checklistEditorView(
                    note: note,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    accent: accent
                )
            } else {
                rawMarkdownEditorView(
                    note: note,
                    binding: binding,
                    primaryText: primaryText,
                    secondaryText: secondaryText
                )
            }

            // 已贴入的图片缩略图展示条（点击打开独立大图预览，悬停可移除）
            if !note.images.isEmpty {
                attachedImagesBar(
                    note: note,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    accent: accent
                )
            }

            // 原文模式下展示网址一键直达条（清单模式正文内已支持直接点击链接，不再重复展示）
            if !note.isChecklistMode {
                let links = NoteLinkExtractor.extractLinks(from: note.content)
                if !links.isEmpty {
                    quickLinksBar(
                        links: links,
                        primaryText: primaryText,
                        accent: accent
                    )
                }
            }

            // 正在录音时的实时转写条
            if isRecordingForThisNote {
                HStack(spacing: 8) {
                    MiniWaveformView(bars: speech.waveformBars, color: accent)
                        .frame(width: 44, height: 16)
                    Text(speech.liveText.isEmpty ? "正在聆听…" : speech.liveText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(primaryText.opacity(0.88))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(accent.opacity(isDark ? 0.16 : 0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
            }

            // 底部栏（边缘吸附恢复 / 进度状态 / 语音追加；拖动贴边时原位淡换吸附提示，零高度跳动）
            bottomActionBar(
                note: note,
                primaryText: primaryText,
                secondaryText: secondaryText,
                accent: accent
            )
        }
        .overlay(alignment: windowState.pendingSnapEdge == .right ? .trailing : .leading) {
            if windowState.pendingSnapEdge == .left || windowState.pendingSnapEdge == .right {
                Capsule()
                    .fill(accent.opacity(0.85))
                    .frame(width: 3, height: 56)
                    .padding(.horizontal, 3)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: windowState.pendingSnapEdge)
    }

    // MARK: - 原文 Markdown 编辑视图

    @ViewBuilder
    private func rawMarkdownEditorView(
        note: StickyNote,
        binding: Binding<StickyNote>,
        primaryText: Color,
        secondaryText: Color
    ) -> some View {
        ZStack(alignment: .topLeading) {
            if note.content.isEmpty {
                Text("写下你的想法，支持 `- [ ]` 待办语法，或点击右上角切换清单视图…")
                    .font(.system(size: note.fontSize, weight: .regular, design: .default))
                    .lineSpacing(3.5)
                    .foregroundStyle(secondaryText.opacity(0.65))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }

            TextEditor(text: binding.content)
                .font(.system(size: note.fontSize, weight: .regular, design: .default))
                .lineSpacing(3.5)
                .foregroundStyle(primaryText.opacity(isDark ? 0.80 : 0.84))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .focused($isBodyFocused)
        }
    }

    // MARK: - 交互式 Markdown 清单 / 待办勾选框视图

    @ViewBuilder
    private func checklistEditorView(
        note: StickyNote,
        primaryText: Color,
        secondaryText: Color,
        accent: Color
    ) -> some View {
        let lines = MarkdownChecklistHelper.parse(note.content)
        let hasAnyTask = lines.contains { $0.isTask }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if !hasAnyTask && !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack {
                        Text("检测到纯文本内容")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText)
                        Spacer()
                        Button("全部转为待办勾选框") {
                            convertAllNonEmptyLinesToTasks(note: note)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.14))
                        .clipShape(Capsule())
                    }
                    .padding(.bottom, 4)
                }

                ForEach(lines) { line in
                    if line.isTask {
                        taskRowView(
                            note: note,
                            lines: lines,
                            line: line,
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                            accent: accent
                        )
                    } else {
                        plainLineRowView(
                            note: note,
                            lines: lines,
                            line: line,
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                            accent: accent
                        )
                    }
                }

                // 底部快捷添加待办输入框
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(accent.opacity(0.8))

                    TextField("添加待办事项（回车确认）…", text: $newTaskDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: note.fontSize - 0.5, weight: .regular, design: .default))
                        .foregroundStyle(primaryText.opacity(isDark ? 0.80 : 0.84))
                        .focused($isNewTaskFocused)
                        .onSubmit {
                            appendNewTaskFromDraft(note: note)
                        }
                }
                .padding(.top, 4)
                .padding(.vertical, 4)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func taskRowView(
        note: StickyNote,
        lines: [MarkdownNoteLine],
        line: MarkdownNoteLine,
        primaryText: Color,
        secondaryText: Color,
        accent: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            // 可点击圆角复选框
            Button {
                var updatedLines = lines
                if let idx = updatedLines.firstIndex(where: { $0.id == line.id }) {
                    updatedLines[idx].isChecked.toggle()
                    saveLines(updatedLines, to: note)
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(line.isChecked ? accent : Color.clear)
                        .frame(width: 16, height: 16)
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(
                            line.isChecked ? accent : secondaryText.opacity(0.55),
                            lineWidth: 1.4
                        )
                        .frame(width: 16, height: 16)
                    if line.isChecked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 2)

            // 行内可编辑待办文本（拦截换行符自动续行下一条待办）
            TextField(
                "待办内容…",
                text: Binding(
                    get: { line.text },
                    set: { newText in
                        if newText.contains("\n") {
                            let parts = newText.components(separatedBy: "\n")
                            let head = parts.first ?? ""
                            let tail = parts.dropFirst().joined(separator: " ")
                            var updatedLines = lines
                            if let idx = updatedLines.firstIndex(where: { $0.id == line.id }) {
                                updatedLines[idx].text = head
                                let nextLine = MarkdownNoteLine(
                                    id: idx + 1,
                                    isTask: true,
                                    indent: updatedLines[idx].indent,
                                    isChecked: false,
                                    text: tail
                                )
                                updatedLines.insert(nextLine, at: idx + 1)
                                saveLines(updatedLines, to: note)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    focusedTaskLineID = idx + 1
                                }
                            }
                        } else {
                            var updatedLines = lines
                            if let idx = updatedLines.firstIndex(where: { $0.id == line.id }) {
                                updatedLines[idx].text = newText
                                saveLines(updatedLines, to: note)
                            }
                        }
                    }
                ),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: note.fontSize, weight: .regular, design: .default))
            .lineSpacing(3)
            .strikethrough(line.isChecked, color: secondaryText.opacity(0.75))
            .foregroundStyle(line.isChecked ? secondaryText.opacity(0.62) : primaryText.opacity(isDark ? 0.80 : 0.84))
            .focused($focusedTaskLineID, equals: line.id)
            .onSubmit {
                insertNewTaskAfter(lineID: line.id, in: lines, note: note)
            }

            if let lineURL = NoteLinkExtractor.firstURL(in: line.text) {
                Button {
                    NSWorkspace.shared.open(lineURL)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
                .help("在浏览器中打开：\(lineURL.absoluteString)")
            }

            if hoveredLineID == line.id {
                Button {
                    var updatedLines = lines
                    updatedLines.removeAll { $0.id == line.id }
                    saveLines(updatedLines, to: note)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(secondaryText.opacity(0.75))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredLineID = hovering ? line.id : (hoveredLineID == line.id ? nil : hoveredLineID)
        }
    }

    @ViewBuilder
    private func plainLineRowView(
        note: StickyNote,
        lines: [MarkdownNoteLine],
        line: MarkdownNoteLine,
        primaryText: Color,
        secondaryText: Color,
        accent: Color
    ) -> some View {
        let trimmed = line.text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            Spacer().frame(height: 4)
        } else if trimmed == "---" || trimmed == "***" {
            Rectangle()
                .fill(primaryText.opacity(isDark ? 0.14 : 0.12))
                .frame(height: 1)
                .padding(.vertical, 4)
        } else {
            HStack(alignment: .top, spacing: 6) {
                let isHeading = trimmed.hasPrefix("#")
                let displayFontSize = trimmed.hasPrefix("# ") ? note.fontSize + 2.5 :
                    (trimmed.hasPrefix("## ") ? note.fontSize + 1.2 : note.fontSize)
                let cleanHeading = isHeading
                    ? String(trimmed.drop(while: { $0 == "#" || $0 == " " }))
                    : line.text

                if let lineURL = NoteLinkExtractor.firstURL(in: line.text), !isHeading {
                    Button {
                        NSWorkspace.shared.open(lineURL)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "link")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(line.text)
                                .font(.system(size: note.fontSize, weight: .regular, design: .default))
                                .underline()
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .help("点击打开：\(lineURL.absoluteString)")
                } else {
                    Text(cleanHeading)
                        .font(.system(
                            size: displayFontSize,
                            weight: isHeading ? .semibold : .regular,
                            design: .default
                        ))
                        .lineSpacing(3)
                        .foregroundStyle(isHeading ? primaryText : primaryText.opacity(isDark ? 0.80 : 0.84))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if hoveredLineID == line.id && !isHeading {
                    Button {
                        var updatedLines = lines
                        if let idx = updatedLines.firstIndex(where: { $0.id == line.id }) {
                            updatedLines[idx].isTask = true
                            updatedLines[idx].isChecked = false
                            saveLines(updatedLines, to: note)
                        }
                    } label: {
                        Image(systemName: "checkmark.square")
                            .font(.system(size: 11))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    .help("转为待办勾选框")
                }
            }
            .padding(.vertical, 1)
            .contentShape(Rectangle())
            .onHover { hovering in
                hoveredLineID = hovering ? line.id : (hoveredLineID == line.id ? nil : hoveredLineID)
            }
        }
    }

    // MARK: - 已贴入图片缩略图条与拖拽/选图处理

    @ViewBuilder
    private func attachedImagesBar(
        note: StickyNote,
        primaryText: Color,
        secondaryText: Color,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("图片 · \(note.images.count) 张（点击放大）")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(secondaryText.opacity(0.85))
                Spacer()
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(note.images) { attachment in
                        ZStack(alignment: .topTrailing) {
                            Button {
                                ImagePreviewWindowController.shared.show(
                                    attachment: attachment,
                                    palette: note.palette
                                )
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    if let nsImg = NoteImageStore.shared.loadImage(for: attachment) {
                                        Image(nsImage: nsImg)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 82, height: 56)
                                            .clipped()
                                    } else {
                                        Rectangle()
                                            .fill(primaryText.opacity(0.08))
                                            .frame(width: 82, height: 56)
                                            .overlay(
                                                Image(systemName: "photo")
                                                    .foregroundStyle(secondaryText)
                                            )
                                    }

                                    Text(attachment.label)
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            LinearGradient(
                                                colors: [.clear, Color.black.opacity(0.62)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                }
                                .frame(width: 82, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            hoveredImageID == attachment.id ? accent : Color.white.opacity(isDark ? 0.16 : 0.45),
                                            lineWidth: hoveredImageID == attachment.id ? 1.4 : 0.8
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .help("点击查看大图：\(attachment.label)")

                            if hoveredImageID == attachment.id {
                                Button {
                                    store.removeImageAttachment(attachmentID: attachment.id, from: note.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 16, height: 16)
                                        .background(Circle().fill(Color.black.opacity(0.65)))
                                }
                                .buttonStyle(.plain)
                                .offset(x: -3, y: 3)
                                .help("移除这张图片")
                            }
                        }
                        .onHover { hovering in
                            hoveredImageID = hovering ? attachment.id : (hoveredImageID == attachment.id ? nil : hoveredImageID)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 3)
            }
        }
        .padding(.top, 3)
    }

    private func pickLocalImages(for targetNoteID: UUID) {
        windowState.isPopoverOpen = true
        let panel = NSOpenPanel()
        panel.title = "选择要贴入便签的图片"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .heic, .webP, .gif, .tiff, .bmp]

        let response = panel.runModal()
        windowState.isPopoverOpen = false
        guard response == .OK else { return }

        for url in panel.urls {
            if let attachment = NoteImageStore.shared.saveImageFile(from: url) {
                store.addImageAttachment(attachment, to: targetNoteID)
            }
        }
    }

    private func handleImageDrop(providers: [NSItemProvider], noteID targetNoteID: UUID) -> Bool {
        var accepted = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var resolvedURL: URL?
                    if let data = item as? Data {
                        resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        resolvedURL = url
                    }
                    guard let fileURL = resolvedURL, NoteImageStore.isImageFileURL(fileURL) else { return }
                    Task { @MainActor in
                        if let attachment = NoteImageStore.shared.saveImageFile(from: fileURL) {
                            store.addImageAttachment(attachment, to: targetNoteID)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.png.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        if let attachment = NoteImageStore.shared.saveImageData(data, label: "拖入图片") {
                            store.addImageAttachment(attachment, to: targetNoteID)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        if let attachment = NoteImageStore.shared.saveImageData(data, label: "拖入图片") {
                            store.addImageAttachment(attachment, to: targetNoteID)
                        }
                    }
                }
            }
        }

        return accepted
    }

    // MARK: - 网址一键直达条

    @ViewBuilder
    private func quickLinksBar(
        links: [ExtractedNoteLink],
        primaryText: Color,
        accent: Color
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(links) { link in
                    Button {
                        NSWorkspace.shared.open(link.url)
                    } label: {
                        HStack(spacing: 4) {
                            Text(link.label)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(primaryText.opacity(0.90))
                                .lineLimit(1)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent.opacity(0.85))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(accent.opacity(isDark ? 0.16 : 0.12))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(accent.opacity(isDark ? 0.28 : 0.22), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("一键打开：\(link.url.absoluteString)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }

    // MARK: - 底部工具栏

    @ViewBuilder
    private func bottomActionBar(
        note: StickyNote,
        primaryText: Color,
        secondaryText: Color,
        accent: Color
    ) -> some View {
        let progress = MarkdownChecklistHelper.progress(in: note.content)
        let hasTasks = progress.total > 0

        let isShowingSnapHint = windowState.pendingSnapEdge == .left || windowState.pendingSnapEdge == .right

        ZStack {
            HStack(spacing: 6) {
                if windowState.dockedEdge != .none {
                    // 一键收起到边缘小浮窗（往贴边方向指的纯图标箭头）
                    let tuckIcon = (windowState.dockedEdge == .right)
                        ? "arrow.right.to.line"
                        : "arrow.left.to.line"
                    let tuckHelp = (windowState.dockedEdge == .right)
                        ? "收起到右边缘"
                        : "收起到左边缘"

                    Button {
                        onTuckRequested()
                    } label: {
                        Image(systemName: tuckIcon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 26, height: 22)
                            .background(Capsule().fill(accent.opacity(isDark ? 0.18 : 0.14)))
                    }
                    .buttonStyle(.plain)
                    .help(tuckHelp)

                    // 取消吸附：纯文字胶囊
                    Button {
                        onUndockRequested()
                    } label: {
                        Text("取消吸附")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(secondaryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(primaryText.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                } else if note.isChecklistMode && hasTasks {
                    Text("\(progress.done)/\(progress.total) 已完成")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(accent.opacity(0.12))
                        .clipShape(Capsule())
                        .allowsHitTesting(false)

                    if progress.done > 0 {
                        Button {
                            clearCompletedTasks(note: note)
                        } label: {
                            Text("清理已完成")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(secondaryText)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule()
                                        .fill(primaryText.opacity(isDark ? 0.09 : 0.065))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text(formattedTime(note.updatedAt))
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(secondaryText.opacity(0.75))
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 4)

                // 右下快捷操作胶囊组（贴图 + 语音）
                HStack(spacing: 2) {
                    Button {
                        pickLocalImages(for: note.id)
                    } label: {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(secondaryText)
                            .frame(width: 26, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("添加本地图片（也支持直接 ⌘V 粘贴截图或拖入图片）")

                    Button {
                        if isRecordingForThisNote {
                            speech.stopRecording()
                        } else {
                            speech.startRecording(target: .note(noteID)) { text in
                                store.appendVoiceText(text, to: noteID)
                            }
                        }
                    } label: {
                        Image(systemName: isRecordingForThisNote ? "stop.fill" : "mic.fill")
                            .font(.system(size: isRecordingForThisNote ? 10 : 11.5, weight: .semibold))
                            .foregroundStyle(isRecordingForThisNote ? .white : accent)
                            .frame(width: 26, height: 24)
                            .background(
                                Circle()
                                    .fill(isRecordingForThisNote ? Color.red.opacity(0.85) : accent.opacity(isDark ? 0.22 : 0.14))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(isRecordingForThisNote ? "停止并写入便签" : (note.isChecklistMode ? "语音转文字并添加为待办项" : "语音转文字追加到当前便签"))
                }
                .padding(2)
                .background(
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.38))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(isDark ? 0.12 : 0.58), lineWidth: 0.6)
                )
            }
            .opacity(isShowingSnapHint ? 0 : 1)

            // 拖动接近边缘时在底栏原位淡入吸附提示，不挤压顶栏与正文
            if isShowingSnapHint {
                Text(snapHintText(for: windowState.pendingSnapEdge))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(isDark ? Color(red: 0.11, green: 0.16, blue: 0.21) : .white)
                    .padding(.horizontal, 11)
                    .frame(height: 22)
                    .background(Capsule().fill(accent))
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 11)
        .padding(.top, 4)
    }

    // MARK: - 清单操作辅助方法

    private func toggleChecklistMode(note: StickyNote) {
        var updated = note
        updated.isChecklistMode.toggle()
        if updated.isChecklistMode && updated.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.content = "- [ ] "
        }
        store.updateNote(updated)
    }

    private func appendNewTaskFromDraft(note: StickyNote) {
        let trimmed = newTaskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var lines = MarkdownChecklistHelper.parse(note.content)
        // 如果最后一行是空行或空白任务，直接替换它
        if let last = lines.last,
           (!last.isTask && last.text.trimmingCharacters(in: .whitespaces).isEmpty) ||
           (last.isTask && last.text.trimmingCharacters(in: .whitespaces).isEmpty) {
            lines[lines.count - 1] = MarkdownNoteLine(
                id: last.id,
                isTask: true,
                indent: "",
                isChecked: false,
                text: trimmed
            )
        } else {
            lines.append(MarkdownNoteLine(
                id: (lines.last?.id ?? -1) + 1,
                isTask: true,
                indent: "",
                isChecked: false,
                text: trimmed
            ))
        }
        newTaskDraft = ""
        saveLines(lines, to: note)
        isNewTaskFocused = true
    }

    private func insertNewTaskAfter(lineID: Int, in lines: [MarkdownNoteLine], note: StickyNote) {
        var updatedLines = lines
        guard let idx = updatedLines.firstIndex(where: { $0.id == lineID }) else { return }
        let newLine = MarkdownNoteLine(
            id: idx + 1,
            isTask: true,
            indent: updatedLines[idx].indent,
            isChecked: false,
            text: ""
        )
        updatedLines.insert(newLine, at: idx + 1)
        saveLines(updatedLines, to: note)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            focusedTaskLineID = idx + 1
        }
    }

    private func convertAllNonEmptyLinesToTasks(note: StickyNote) {
        let lines = MarkdownChecklistHelper.parse(note.content)
        let converted = lines.map { line -> MarkdownNoteLine in
            let t = line.text.trimmingCharacters(in: .whitespaces)
            if line.isTask || t.isEmpty || t.hasPrefix("#") || t == "---" {
                return line
            }
            var copy = line
            copy.isTask = true
            copy.isChecked = false
            return copy
        }
        saveLines(converted, to: note)
    }

    private func clearCompletedTasks(note: StickyNote) {
        let lines = MarkdownChecklistHelper.parse(note.content)
        let remaining = lines.filter { !($0.isTask && $0.isChecked) }
        saveLines(remaining, to: note)
    }

    private func saveLines(_ lines: [MarkdownNoteLine], to note: StickyNote) {
        var updated = note
        updated.content = MarkdownChecklistHelper.serialize(lines)
        store.updateNote(updated)
    }

    // MARK: - 色系与磨砂调节面板

    @ViewBuilder
    private func stylePopoverContent(note: StickyNote, binding: Binding<StickyNote>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("莫兰迪色系")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ForEach(MorandiPalette.allCases) { p in
                    Button {
                        var updated = note
                        updated.palette = p
                        store.updateNote(updated)
                    } label: {
                        VStack(spacing: 4) {
                            Circle()
                                .fill(p.swatchColor)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            note.palette == p ? Color.primary : Color.white.opacity(0.5),
                                            lineWidth: note.palette == p ? 2.2 : 1
                                        )
                                )
                            Text(String(p.displayName.prefix(2)))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(p.displayName)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("玻璃通透度")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    let textureLabel: String = {
                        if note.opacityLevel <= 0.36 { return "清透琉璃" }
                        if note.opacityLevel <= 0.64 { return "柔光玻璃" }
                        return "奶雾质感"
                    }()
                    Text("\(textureLabel) · \(Int((1 - note.opacityLevel) * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Slider(value: binding.opacityLevel, in: 0.22...0.85)
                    .controlSize(.small)
            }

            HStack {
                Text("文字大小")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button {
                    var updated = note
                    updated.fontSize = max(11, updated.fontSize - 1)
                    store.updateNote(updated)
                } label: {
                    Text("A-")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Text("\(Int(note.fontSize))")
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(width: 24)

                Button {
                    var updated = note
                    updated.fontSize = min(24, updated.fontSize + 1)
                    store.updateNote(updated)
                } label: {
                    Text("A+")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 248)
    }

    private func headerIconButton(
        systemName: String,
        help: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        StickyHeaderIconButton(
            systemName: systemName,
            helpText: help,
            color: color,
            isDark: isDark,
            action: action
        )
    }

    private func deleteThisNote() {
        AppDelegate.shared?.closeWindowForNote(id: noteID)
        store.deleteNote(id: noteID)
    }

    private func snapHintText(for edge: DockEdge) -> String {
        switch edge {
        case .left:  return "松手吸附到左边缘"
        case .right: return "松手吸附到右边缘"
        default:     return ""
        }
    }

    private func formattedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

/// 顶栏胶囊内独立悬停微光图标按钮
private struct StickyHeaderIconButton: View {
    let systemName: String
    let helpText: String
    let color: Color
    let isDark: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(color.opacity(isHovering ? 1.0 : 0.90))
                .frame(width: 20, height: 22)
                .background(
                    Circle()
                        .fill(
                            isHovering
                                ? (isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.55))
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

/// 迷你动态声波视图
struct MiniWaveformView: View {
    let bars: [CGFloat]
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(bars.suffix(10).enumerated()), id: \.offset) { _, val in
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: max(3, val * 16))
            }
        }
        .animation(.linear(duration: 0.06), value: bars)
    }
}
