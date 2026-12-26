import AppKit
import SwiftUI
import Carbon
import Darwin

final class SingleInstanceLock {
    private let fd: Int32

    private init(fd: Int32) {
        self.fd = fd
    }

    deinit {
        close(fd)
    }

    static func acquire() -> SingleInstanceLock? {
        let fm = FileManager.default
        guard let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = appSupport.appendingPathComponent("MorandiNotes", isDirectory: true)
        if !fm.fileExists(atPath: directory.path) {
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                return nil
            }
        }
        let path = directory.appendingPathComponent(".instance.lock").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return nil
        }
        let pidText = "\(getpid())\n"
        _ = ftruncate(fd, 0)
        _ = lseek(fd, 0, SEEK_SET)
        _ = pidText.withCString { write(fd, $0, strlen($0)) }
        return SingleInstanceLock(fd: fd)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?

    private let instanceLock: SingleInstanceLock
    private let store = NotesStore.shared
    private let clipboard = ClipboardManager.shared
    private var noteControllers: [UUID: StickyNoteWindowController] = [:]
    private var capsuleController: FlashCapsuleWindowController?
    private var statusPanelController: StatusPanelController?
    private var translationSettingsController: TranslationSettingsWindowController?
    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var activeHotkeyLabel: String = "⌥Space"

    init(instanceLock: SingleInstanceLock) {
        self.instanceLock = instanceLock
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSApp.setActivationPolicy(.accessory)

        AppearanceHelper.apply(store.settings.appearanceMode)
        setupMainMenuForStandardShortcuts()
        clipboard.startMonitoring()

        self.statusPanelController = StatusPanelController(
            store: store,
            clipboard: clipboard,
            menuProvider: { [weak self] in
                self?.buildStatusMenu(compactForPopover: true) ?? NSMenu()
            }
        )

        setupStatusBarItem()
        setupGlobalHotKey()

        // 恢复所有保存的便签窗口
        for note in store.notes {
            openWindowForNote(note, makeKey: false)
        }

        // 启动闪念胶囊悬浮条
        let capsule = FlashCapsuleWindowController(store: store)
        self.capsuleController = capsule
        if store.settings.capsuleVisible {
            capsule.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboard.stopMonitoring()
        clipboard.save()
        store.saveImmediately()
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
    }

    // MARK: - 便签窗口管理

    func openWindowForNote(_ note: StickyNote, makeKey: Bool) {
        if let existing = noteControllers[note.id] {
            if makeKey {
                existing.makeKeyAndShow()
            } else {
                existing.show()
            }
            return
        }
        let controller = StickyNoteWindowController(note: note, store: store)
        noteControllers[note.id] = controller
        if makeKey {
            controller.makeKeyAndShow()
        } else {
            controller.show()
        }
    }

    func focusWindowForNote(id: UUID) {
        noteControllers[id]?.makeKeyAndShow()
    }

    func closeWindowForNote(id: UUID) {
        noteControllers[id]?.close()
        noteControllers.removeValue(forKey: id)
    }

    // MARK: - 闪念胶囊全局控制

    func toggleFlashCapsuleVoice() {
        capsuleController?.toggleVoiceRecording()
    }

    func openTranslationSettings() {
        statusPanelController?.dismissIfUnpinned()
        if translationSettingsController == nil {
            translationSettingsController = TranslationSettingsWindowController(store: store)
        }
        translationSettingsController?.show()
    }

    // MARK: - 状态栏图标与菜单（左键磨砂弹窗 · 右键完整菜单）

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "note.text", accessibilityDescription: "MorandiNotes")
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || event?.type == .rightMouseDown
            || (event?.modifierFlags.contains(.control) ?? false)

        if isRightClick {
            statusPanelController?.hide(recordDismissTime: false)
            let menu = buildStatusMenu()
            menu.delegate = self
            statusItem?.menu = menu
            sender.performClick(nil)
            statusItem?.menu = nil
        } else {
            statusPanelController?.toggle(relativeTo: sender)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        if statusItem?.menu === menu {
            statusItem?.menu = nil
        }
    }

    func buildStatusMenu(compactForPopover: Bool = false) -> NSMenu {
        let menu = NSMenu()
        populateStatusMenu(menu, compactForPopover: compactForPopover)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateStatusMenu(menu, compactForPopover: false)
    }

    private func populateStatusMenu(_ menu: NSMenu, compactForPopover: Bool) {
        menu.removeAllItems()

        if !compactForPopover {
            let newNoteItem = NSMenuItem(title: "新建莫兰迪便签", action: #selector(actionNewNote), keyEquivalent: "n")
            newNoteItem.target = self
            menu.addItem(newNoteItem)
        }

        let voiceItem = NSMenuItem(title: "闪念胶囊语音记录 (\(activeHotkeyLabel))", action: #selector(actionTriggerVoice), keyEquivalent: "")
        voiceItem.target = self
        menu.addItem(voiceItem)

        let voiceNewNoteItem = NSMenuItem(title: "每次语音生成独立新便签", action: #selector(actionToggleVoiceCreatesNewNote), keyEquivalent: "")
        voiceNewNoteItem.target = self
        voiceNewNoteItem.state = store.settings.voiceCreatesNewNote ? .on : .off
        menu.addItem(voiceNewNoteItem)

        if !compactForPopover {
            let capsuleToggleTitle = (capsuleController?.panel.isVisible ?? false) ? "隐藏闪念胶囊悬浮条" : "显示闪念胶囊悬浮条"
            let capsuleToggleItem = NSMenuItem(title: capsuleToggleTitle, action: #selector(actionToggleCapsule), keyEquivalent: "")
            capsuleToggleItem.target = self
            menu.addItem(capsuleToggleItem)
        }

        menu.addItem(NSMenuItem.separator())

        let expandAllItem = NSMenuItem(title: "展开所有边缘吸附便签", action: #selector(actionExpandAllDocked), keyEquivalent: "")
        expandAllItem.target = self
        menu.addItem(expandAllItem)

        let showAllItem = NSMenuItem(title: "前置所有便签", action: #selector(actionBringAllToFront), keyEquivalent: "")
        showAllItem.target = self
        menu.addItem(showAllItem)

        // 快速定位任意便签
        if !store.notes.isEmpty {
            let notesSubmenu = NSMenu()
            for note in store.notes {
                let rawTitle = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = note.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: .newlines).first ?? "空白便签"
                let label = rawTitle.isEmpty ? String(fallback.prefix(18)) : rawTitle
                let mi = NSMenuItem(
                    title: "\(note.palette.displayName) · \(label.isEmpty ? "空白便签" : label)",
                    action: #selector(actionSelectNote(_:)),
                    keyEquivalent: ""
                )
                mi.target = self
                mi.representedObject = note.id
                notesSubmenu.addItem(mi)
            }
            let listItem = NSMenuItem(title: "所有便签 (\(store.notes.count))", action: nil, keyEquivalent: "")
            listItem.submenu = notesSubmenu
            menu.addItem(listItem)
        }

        menu.addItem(NSMenuItem.separator())

        // 剪贴板保留条数子菜单
        let limitSubmenu = NSMenu()
        let currentLimit = clipboard.maxEntryCount
        for limit in ClipboardManager.availableLimits {
            let label = (limit == 80) ? "\(limit) 条（默认）" : "\(limit) 条"
            let mi = NSMenuItem(title: label, action: #selector(actionChangeClipboardLimit(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = limit
            mi.state = (currentLimit == limit) ? .on : .off
            limitSubmenu.addItem(mi)
        }
        let limitItem = NSMenuItem(title: "剪贴板保留条数 (\(currentLimit) 条)", action: nil, keyEquivalent: "")
        limitItem.submenu = limitSubmenu
        menu.addItem(limitItem)

        // 外观日夜模式子菜单
        let appearanceSubmenu = NSMenu()
        for mode in AppAppearanceMode.allCases {
            let mi = NSMenuItem(title: mode.displayName, action: #selector(actionChangeAppearance(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            mi.state = (store.settings.appearanceMode == mode) ? .on : .off
            appearanceSubmenu.addItem(mi)
        }
        let appearanceItem = NSMenuItem(title: "日夜外观模式", action: nil, keyEquivalent: "")
        appearanceItem.submenu = appearanceSubmenu
        menu.addItem(appearanceItem)

        let aiSettingsTitle: String
        if let activeBadge = store.activeAIProviderBadge {
            aiSettingsTitle = "AI 翻译设置（\(activeBadge)）…"
        } else {
            aiSettingsTitle = "AI 翻译设置…"
        }
        let aiSettingsItem = NSMenuItem(
            title: aiSettingsTitle,
            action: #selector(actionOpenTranslationSettings),
            keyEquivalent: ""
        )
        aiSettingsItem.target = self
        menu.addItem(aiSettingsItem)

        let launchItem = NSMenuItem(title: "开机自动启动", action: #selector(actionToggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = LaunchAtLoginManager.isEnabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出 MorandiNotes", action: #selector(actionQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func actionNewNote() {
        let note = store.createNote()
        openWindowForNote(note, makeKey: true)
    }

    @objc private func actionTriggerVoice() {
        toggleFlashCapsuleVoice()
    }

    func toggleCapsuleVisibility() {
        guard let capsuleController else { return }
        if capsuleController.panel.isVisible {
            capsuleController.hide()
            store.settings.capsuleVisible = false
        } else {
            capsuleController.show()
            store.settings.capsuleVisible = true
        }
        store.saveImmediately()
    }

    @objc private func actionToggleCapsule() {
        toggleCapsuleVisibility()
    }

    @objc private func actionToggleVoiceCreatesNewNote() {
        store.settings.voiceCreatesNewNote.toggle()
        store.saveImmediately()
    }

    @objc private func actionExpandAllDocked() {
        for controller in noteControllers.values {
            controller.undockToCenterIfNeeded()
        }
    }

    @objc private func actionBringAllToFront() {
        NSApp.activate(ignoringOtherApps: true)
        for controller in noteControllers.values {
            controller.show()
            controller.panel.orderFront(nil)
        }
        capsuleController?.show()
    }

    @objc private func actionSelectNote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        focusWindowForNote(id: id)
    }

    @objc private func actionChangeClipboardLimit(_ sender: NSMenuItem) {
        guard let limit = sender.representedObject as? Int else { return }
        store.settings.clipboardMaxCount = limit
        store.saveImmediately()
        clipboard.updateMaxEntryCount(limit)
    }

    @objc private func actionChangeAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = AppAppearanceMode(rawValue: raw) else { return }
        store.settings.appearanceMode = mode
        AppearanceHelper.apply(mode)
        store.saveImmediately()
    }

    @objc private func actionToggleLaunchAtLogin() {
        let next = !LaunchAtLoginManager.isEnabled
        LaunchAtLoginManager.setEnabled(next)
    }

    @objc private func actionOpenTranslationSettings() {
        openTranslationSettings()
    }

    @objc private func actionQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - 标准编辑快捷键菜单（保证无边框弹窗内 Cmd+C/V/A/Z 正常）

    private func setupMainMenuForStandardShortcuts() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 MorandiNotes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - 全局快捷键注册（无需辅助功能权限）

    private func setupGlobalHotKey() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                Task { @MainActor in
                    AppDelegate.shared?.toggleFlashCapsuleVoice()
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            nil
        )

        let signature = OSType(0x4D524E44) // 'MRND'
        let hotKeyID = EventHotKeyID(signature: signature, id: 1)

        // 首选 Option + Space
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        if status == noErr, let ref {
            self.hotKeyRef = ref
            self.activeHotkeyLabel = "⌥Space"
        } else {
            // 若 ⌥Space 已被其他软件占用，退避到 Control + Option + Space
            let fallbackStatus = RegisterEventHotKey(
                UInt32(kVK_Space),
                UInt32(controlKey | optionKey),
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if fallbackStatus == noErr, let ref {
                self.hotKeyRef = ref
                self.activeHotkeyLabel = "⌃⌥Space"
            }
        }
    }
}

// 启动 App
MainActor.assumeIsolated {
    guard let instanceLock = SingleInstanceLock.acquire() else {
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate(instanceLock: instanceLock)
    app.delegate = delegate
    app.run()
}
