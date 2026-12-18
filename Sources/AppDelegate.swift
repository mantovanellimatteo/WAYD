import Cocoa
import SwiftUI
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var timer: Timer?
    var minuteTimer: Timer?
    
    // Settings (persisted in Prefs)
    var promptInterval: TimeInterval {
        get { Prefs.promptInterval }
        set { Prefs.promptInterval = newValue }
    }
    var promptEnabled: Bool {
        get { Prefs.promptEnabled }
        set { Prefs.promptEnabled = newValue }
    }
    var overtimeUntil: Date? {
        get { Prefs.overtimeUntil }
        set { Prefs.overtimeUntil = newValue }
    }
    
    var isOvertimeActive: Bool {
        guard let until = overtimeUntil else { return false }
        if Date() < until {
            return true
        } else {
            overtimeUntil = nil
            return false
        }
    }
    
    func isWithinWorkingHours() -> Bool {
        guard Prefs.workHoursEnabled else { return true }
        
        let now = Date()
        let calendar = Calendar.current
        
        if Prefs.workDaysOption == "weekdays" {
            let weekday = calendar.component(.weekday, from: now)
            // 1 = Sunday, 7 = Saturday
            if weekday == 1 || weekday == 7 {
                return false
            }
        }
        
        let currentMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let startMinutes = Prefs.workStartHour * 60 + Prefs.workStartMinute
        let endMinutes = Prefs.workEndHour * 60 + Prefs.workEndMinute
        
        if startMinutes <= endMinutes {
            return currentMinutes >= startMinutes && currentMinutes < endMinutes
        } else {
            return currentMinutes >= startMinutes || currentMinutes < endMinutes
        }
    }
    
    func isActivityAllowed() -> Bool {
        if isOvertimeActive {
            return true
        }
        return isWithinWorkingHours()
    }
    
    // Windows
    var promptWindow: NSWindow?
    var historyWindow: NSWindow?
    var aboutWindow: NSWindow?
    var settingsWindow: NSWindow?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Create Status Item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if statusItem.button != nil {
            updateStatusBarImage()
            updateStatusBarTitle()
        }
        
        // Build Menu
        buildMenu()
        buildMainMenu()
        
        // Start Timer
        startTimer()
        startMinuteCheck()
        Updater.shared.startAutomaticChecks()
        
        // Listen for changes
        NotificationCenter.default.addObserver(self, selector: #selector(lastEntryChanged), name: .lastEntryChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: .settingsChanged, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        
        // Prompt immediately on launch after a small delay only if in activity time
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            if self.promptEnabled && self.isActivityAllowed() {
                self.showPromptWindow(isCorrection: false)
            }
        }
    }
    
    // Clicking the Dock icon (shown only while the log window is open) brings it back
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if historyWindow != nil {
            showHistoryWindow()
        }
        return true
    }

    @objc func lastEntryChanged() {
        updateStatusBarTitle()
        buildMenu() // Rebuild menu to update the "Ultimo log" label
    }
    
    @objc func settingsChanged() {
        startTimer()
        updateStatusBarImage()
        updateStatusBarTitle()
        buildMenu()
    }
    
    func updateStatusBarTitle() {
        guard let button = statusItem.button else { return }
        let lastEntry = LogManager.shared.getLastEntry()
        if !lastEntry.isEmpty {
            // Trim to prevent menu bar overflow
            let trimmed = lastEntry.count > 25 ? String(lastEntry.prefix(22)) + "..." : lastEntry
            button.title = " " + trimmed
        } else {
            button.title = ""
        }
    }
    
    func updateStatusBarImage() {
        guard let button = statusItem.button else { return }
        
        if !promptEnabled {
            if let image = NSImage(systemSymbolName: "clock", accessibilityDescription: "WAYD (Disattivato)") {
                image.isTemplate = true
                button.image = image
            }
            button.alphaValue = 0.35
        } else if isOvertimeActive {
            if let image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "WAYD (Straordinario)") {
                image.isTemplate = true
                button.image = image
            }
            button.alphaValue = 1.0
        } else if !isWithinWorkingHours() {
            if let image = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "WAYD (Fuori orario)") {
                image.isTemplate = true
                button.image = image
            }
            button.alphaValue = 0.55
        } else {
            if let image = NSImage(systemSymbolName: "clock", accessibilityDescription: "WAYD") {
                image.isTemplate = true
                button.image = image
            }
            button.alphaValue = 1.0
        }
    }
    
    // Application menu: shown in the menu bar only while WAYD is in the Dock,
    // but its shortcuts (⌘W, ⌘Q, ⌘C/⌘V/⌘A...) work in every WAYD window
    func buildMainMenu() {
        let mainMenu = NSMenu()
        
        func addSubmenu(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach { menu.addItem($0) }
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            mainMenu.addItem(holder)
        }
        
        func item(_ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil,
                  modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
            menuItem.keyEquivalentModifierMask = modifiers
            menuItem.target = target
            return menuItem
        }
        
        addSubmenu("WAYD", [
            item("Info su WAYD", #selector(aboutClicked), "", target: self),
            item("Controlla aggiornamenti...", #selector(checkUpdatesClicked), "", target: self),
            .separator(),
            item("Impostazioni...", #selector(settingsClicked), ",", target: self),
            .separator(),
            item("Esci da WAYD", #selector(quitClicked), "q", target: self),
        ])
        // nil target: sent to the focused text field / window
        addSubmenu("Modifica", [
            item("Annulla", Selector(("undo:")), "z"),
            item("Ripristina", Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            item("Taglia", #selector(NSText.cut(_:)), "x"),
            item("Copia", #selector(NSText.copy(_:)), "c"),
            item("Incolla", #selector(NSText.paste(_:)), "v"),
            item("Seleziona tutto", #selector(NSText.selectAll(_:)), "a"),
        ])
        addSubmenu("Finestra", [
            item("Riduci", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Chiudi", #selector(NSWindow.performClose(_:)), "w"),
        ])
        
        NSApp.mainMenu = mainMenu
    }
    
    func buildMenu() {
        let menu = NSMenu()
        
        let lastEntry = LogManager.shared.getLastEntry()
        if !lastEntry.isEmpty {
            let lastItem = NSMenuItem(title: "Ultimo log: \(lastEntry)", action: nil, keyEquivalent: "")
            lastItem.isEnabled = false
            menu.addItem(lastItem)
            menu.addItem(NSMenuItem.separator())
        }
        
        let newEntryItem = NSMenuItem(title: "Inserisci nuova attività...", action: #selector(newEntryClicked), keyEquivalent: "n")
        newEntryItem.target = self
        menu.addItem(newEntryItem)
        
        let correctLastItem = NSMenuItem(title: "Modifica ultima voce...", action: #selector(correctLastClicked), keyEquivalent: "e")
        correctLastItem.target = self
        correctLastItem.isEnabled = !lastEntry.isEmpty
        menu.addItem(correctLastItem)
        
        let viewLogItem = NSMenuItem(title: "Visualizza registro log...", action: #selector(viewLogClicked), keyEquivalent: "l")
        viewLogItem.target = self
        menu.addItem(viewLogItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Status & Overtime Section
        if !promptEnabled {
            let disabledItem = NSMenuItem(title: "⚠️ Prompt disattivato manualmente", action: nil, keyEquivalent: "")
            disabledItem.isEnabled = false
            menu.addItem(disabledItem)
        } else if isOvertimeActive {
            let df = DateFormatter()
            df.dateFormat = "HH:mm"
            let untilStr = overtimeUntil != nil ? df.string(from: overtimeUntil!) : ""
            let otItem = NSMenuItem(title: "⚡ Straordinario attivo (fino alle \(untilStr))", action: nil, keyEquivalent: "")
            otItem.isEnabled = false
            menu.addItem(otItem)
            
            let stopOtItem = NSMenuItem(title: "Termina straordinario", action: #selector(stopOvertimeClicked), keyEquivalent: "")
            stopOtItem.target = self
            menu.addItem(stopOtItem)
        } else if !isWithinWorkingHours() {
            let restItem = NSMenuItem(title: "🌙 Fuori orario lavorativo (In pausa)", action: nil, keyEquivalent: "")
            restItem.isEnabled = false
            menu.addItem(restItem)
            
            let overtimeMenu = NSMenu()
            
            let item1h = NSMenuItem(title: "Attiva per 1 ora", action: #selector(overtime1HourClicked), keyEquivalent: "")
            item1h.target = self
            overtimeMenu.addItem(item1h)
            
            let item2h = NSMenuItem(title: "Attiva per 2 ore", action: #selector(overtime2HoursClicked), keyEquivalent: "")
            item2h.target = self
            overtimeMenu.addItem(item2h)
            
            let itemMidnight = NSMenuItem(title: "Attiva per questa sera (fino a mezzanotte)", action: #selector(overtimeMidnightClicked), keyEquivalent: "")
            itemMidnight.target = self
            overtimeMenu.addItem(itemMidnight)
            
            let resumeSubmenu = NSMenuItem(title: "Riprendi temporaneamente...", action: nil, keyEquivalent: "")
            resumeSubmenu.submenu = overtimeMenu
            menu.addItem(resumeSubmenu)
        } else {
            let activeItem = NSMenuItem(title: "🟢 In orario lavorativo (Attivo)", action: nil, keyEquivalent: "")
            activeItem.isEnabled = false
            menu.addItem(activeItem)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // Enable/Disable Prompt
        let togglePromptItem = NSMenuItem(title: "Prompt attivo", action: #selector(togglePromptClicked), keyEquivalent: "")
        togglePromptItem.target = self
        togglePromptItem.state = promptEnabled ? .on : .off
        menu.addItem(togglePromptItem)
        
        // Frequency Submenu
        let freqMenu = NSMenu()
        let intervals: [(String, TimeInterval)] = [
            ("15 Minuti", 900),
            ("30 Minuti", 1800),
            ("1 Ora", 3600),
            ("2 Ore", 7200)
        ]
        for (label, seconds) in intervals {
            let item = NSMenuItem(title: label, action: #selector(changeIntervalClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            item.state = (promptInterval == seconds) ? .on : .off
            freqMenu.addItem(item)
        }
        
        let freqSubmenuItem = NSMenuItem(title: "Frequenza prompt", action: nil, keyEquivalent: "")
        freqSubmenuItem.submenu = freqMenu
        menu.addItem(freqSubmenuItem)
        
        let settingsItem = NSMenuItem(title: "Impostazioni orario di lavoro...", action: #selector(settingsClicked), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        let startupItem = NSMenuItem(title: "Avvia al login", action: #selector(launchAtLoginClicked), keyEquivalent: "")
        startupItem.target = self
        switch SMAppService.mainApp.status {
        case .enabled: startupItem.state = .on
        case .requiresApproval: startupItem.state = .mixed // waiting for approval in System Settings
        default: startupItem.state = .off
        }
        menu.addItem(startupItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let updateItem = NSMenuItem(title: "Controlla aggiornamenti...", action: #selector(checkUpdatesClicked), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        
        let aboutItem = NSMenuItem(title: "Info su WAYD", action: #selector(aboutClicked), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        
        let quitItem = NSMenuItem(title: "Esci", action: #selector(quitClicked), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        statusItem.menu = menu
    }
    
    @objc func newEntryClicked() {
        showPromptWindow(isCorrection: false)
    }
    
    @objc func correctLastClicked() {
        showPromptWindow(isCorrection: true)
    }
    
    // Real login item toggle (SMAppService, macOS 13+)
    @objc func launchAtLoginClicked() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Impossibile modificare l'avvio al login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        if service.status == .requiresApproval {
            // macOS wants the user to allow it in System Settings > Login Items
            SMAppService.openSystemSettingsLoginItems()
        }
        buildMenu()
    }
    
    @objc func viewLogClicked() {
        showHistoryWindow()
    }
    
    @objc func settingsClicked() {
        showSettingsWindow()
    }
    
    @objc func overtime1HourClicked() {
        startOvertime(hours: 1.0)
    }
    
    @objc func overtime2HoursClicked() {
        startOvertime(hours: 2.0)
    }
    
    @objc func overtimeMidnightClicked() {
        startOvertimeUntilMidnight()
    }
    
    @objc func stopOvertimeClicked() {
        cancelOvertime()
    }
    
    func startOvertime(hours: Double) {
        overtimeUntil = Date().addingTimeInterval(hours * 3600)
        updateStatusBarImage()
        updateStatusBarTitle()
        buildMenu()
        showPromptWindow(isCorrection: false)
    }
    
    func startOvertimeUntilMidnight() {
        let calendar = Calendar.current
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()),
           let midnight = calendar.date(bySettingHour: 0, minute: 0, second: 0, of: tomorrow) {
            overtimeUntil = midnight
        } else {
            overtimeUntil = Date().addingTimeInterval(4 * 3600)
        }
        updateStatusBarImage()
        updateStatusBarTitle()
        buildMenu()
        showPromptWindow(isCorrection: false)
    }
    
    func cancelOvertime() {
        overtimeUntil = nil
        updateStatusBarImage()
        updateStatusBarTitle()
        buildMenu()
    }
    
    @objc func togglePromptClicked() {
        promptEnabled.toggle()
        buildMenu()
        updateStatusBarImage()
        if promptEnabled {
            startTimer()
        } else {
            stopTimer()
        }
    }
    
    @objc func changeIntervalClicked(_ sender: NSMenuItem) {
        if let seconds = sender.representedObject as? TimeInterval {
            promptInterval = seconds
            buildMenu()
            if promptEnabled {
                startTimer()
            }
        }
    }
    
    @objc func checkUpdatesClicked() {
        Updater.shared.checkForUpdates(userInitiated: true)
    }
    
    @objc func aboutClicked() {
        showAboutWindow()
    }
    
    @objc func quitClicked() {
        NSApplication.shared.terminate(self)
    }
    
    // MARK: - Prompt timer (aligned to the clock: :00, :15, :30, :45...)
    
    func startTimer() {
        stopTimer()
        guard promptEnabled else { return }
        let fireDate = nextPromptDate(after: Date())
        let newTimer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            self?.promptTimerFired()
        }
        newTimer.tolerance = 2
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }
    
    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    // Next multiple of the prompt interval counted from midnight
    // (the intervals all divide a day evenly)
    func nextPromptDate(after now: Date) -> Date {
        let startOfDay = Calendar.current.startOfDay(for: now)
        let elapsed = now.timeIntervalSince(startOfDay) + 1 // +1 s: never the slot we are in
        let slots = (elapsed / promptInterval).rounded(.up)
        return startOfDay.addingTimeInterval(slots * promptInterval)
    }
    
    func promptTimerFired() {
        startTimer() // schedule the next slot first
        _ = isOvertimeActive
        updateStatusBarImage()
        buildMenu()
        
        guard promptEnabled && isActivityAllowed() else { return }
        
        if isUserAway() {
            // Don't ask now: ask once when the user is back, for the whole absence
            if awaySince == nil {
                awaySince = Date().addingTimeInterval(-min(idleSeconds(), promptInterval * 8))
            }
            // An unanswered prompt from before leaving would be stale
            promptWindow?.close()
            return
        }
        showPromptWindow(isCorrection: false)
    }
    
    func startMinuteCheck() {
        minuteTimer?.invalidate()
        minuteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            _ = self.isOvertimeActive
            self.updateStatusBarImage()
            self.buildMenu()
            self.checkUserReturned()
        }
    }
    
    // MARK: - Absence detection
    
    // Start of the current absence, if a prompt was skipped because the user was away
    var awaySince: Date?
    let awayIdleThreshold: TimeInterval = 10 * 60
    
    func idleSeconds() -> TimeInterval {
        // Seconds since the last keyboard/mouse/trackpad event in this session
        let anyInput = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
    
    func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) == true
    }
    
    func isUserAway() -> Bool {
        return isScreenLocked() || idleSeconds() >= awayIdleThreshold
    }
    
    func checkUserReturned() {
        guard let since = awaySince else { return }
        // Back = unlocked and used the Mac in the last minute
        guard !isScreenLocked() && idleSeconds() < 60 else { return }
        awaySince = nil
        
        let now = Date()
        guard promptEnabled && isActivityAllowed(),
              Calendar.current.isDate(since, inSameDayAs: now),
              now.timeIntervalSince(since) >= awayIdleThreshold else { return }
        showAwayPrompt(since: since)
    }
    
    @objc func systemWillSleep() {
        if awaySince == nil && promptEnabled && isActivityAllowed() {
            awaySince = Date()
        }
    }
    
    @objc func systemDidWake() {
        startTimer() // re-align to the clock after sleep
    }
    
    func showAwayPrompt(since: Date) {
        promptWindow?.close()
        let minutesAway = Date().timeIntervalSince(since) / 60
        // Rounded to the prompt frequency, at least one slot ("spannometrico")
        let slot = Double(Prefs.promptIntervalMinutes)
        let accounted = Int(max(1, (minutesAway / slot).rounded()) * slot)
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        let subtitle = "Dalle \(df.string(from: since)) alle \(df.string(from: Date())): conteggiato come \(formatDuration(seconds: TimeInterval(accounted * 60)))"
        showPromptWindow(isCorrection: false, awayMinutes: accounted, subtitle: subtitle)
    }
    
    // MARK: - Windows Management
    
    func showPromptWindow(isCorrection: Bool = false, awayMinutes: Int? = nil, subtitle: String? = nil) {
        // Force the app to take focus, bringing the popup to the front
        NSApp.activate(ignoringOtherApps: true)
        
        if promptWindow != nil {
            promptWindow?.makeKeyAndOrderFront(nil)
            return
        }
        
        let title: String
        if isCorrection {
            title = "Modifica ultima attività:"
        } else if awayMinutes != nil {
            title = "Cosa hai fatto mentre eri via?"
        } else {
            title = "Cosa stai facendo?"
        }
        let initialText = isCorrection ? LogManager.shared.getLastEntry() : ""
        
        let contentView = PromptView(
            title: title,
            subtitle: subtitle,
            cancelTitle: awayMinutes != nil ? "Ero in pausa" : "Annulla",
            initialText: initialText,
            showQuickPicks: !isCorrection,
            onSave: { [weak self] text in
                if isCorrection {
                    LogManager.shared.correctLastEntry(newActivity: text)
                } else {
                    LogManager.shared.logActivity(text, intervalMinutes: awayMinutes ?? Prefs.promptIntervalMinutes)
                }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.promptWindow?.close()
                    self.promptWindow = nil
                    self.updateStatusBarTitle()
                    self.buildMenu()
                }
            },
            onCancel: { [weak self] in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.promptWindow?.close()
                    self.promptWindow = nil
                }
            }
        )
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 200),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "WAYD"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Hosting controller resizes the window to fit the view (suggestion list)
        let hosting = NSHostingController(rootView: contentView)
        hosting.sizingOptions = .preferredContentSize
        window.contentViewController = hosting
        window.center()
        window.isMovableByWindowBackground = true
        window.level = .floating // Keep it on top of other app windows
        window.isReleasedWhenClosed = false
        
        // Handle window manual close by clicking 'x'
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { [weak self] _ in
            self?.promptWindow = nil
        }
        
        self.promptWindow = window
        window.makeKeyAndOrderFront(nil)
    }
    
    func showHistoryWindow() {
        // While the log window is open, show WAYD in the Dock so the window
        // can always be found again (clicking the Dock icon brings it back)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let window = historyWindow {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            return
        }
        
        let contentView = HistoryView()
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Registro Attività (WAYD)"
        window.contentView = NSHostingView(rootView: contentView)
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating // Always on top of other apps' windows

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { [weak self] _ in
            self?.historyWindow = nil
            // Back to a menu-bar-only app: remove the Dock icon
            NSApp.setActivationPolicy(.accessory)
        }
        
        self.historyWindow = window
        window.makeKeyAndOrderFront(nil)
    }
    
    func showSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        
        if settingsWindow != nil {
            settingsWindow?.makeKeyAndOrderFront(nil)
            return
        }
        
        let contentView = SettingsView()
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 450, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Impostazioni"
        window.contentView = NSHostingView(rootView: contentView)
        window.isReleasedWhenClosed = false
        
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { [weak self] _ in
            self?.settingsWindow = nil
        }
        
        self.settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }
    
    func showAboutWindow() {
        NSApp.activate(ignoringOtherApps: true)
        
        if aboutWindow != nil {
            aboutWindow?.makeKeyAndOrderFront(nil)
            return
        }
        
        let contentView = AboutView()
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Informazioni"
        window.contentView = NSHostingView(rootView: contentView)
        window.isReleasedWhenClosed = false
        
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { [weak self] _ in
            self?.aboutWindow = nil
        }
        
        self.aboutWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}

