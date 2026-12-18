import Foundation

// Single place for every persisted setting: UserDefaults keys and their defaults
enum Prefs {
    private static let defaults = UserDefaults.standard

    private static func bool(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? value : defaults.bool(forKey: key)
    }

    private static func int(_ key: String, default value: Int) -> Int {
        defaults.object(forKey: key) == nil ? value : defaults.integer(forKey: key)
    }

    // Seconds between prompts (15 min, 30 min, 1 h, 2 h)
    static var promptInterval: TimeInterval {
        get {
            let stored = defaults.double(forKey: "promptInterval")
            return stored > 0 ? stored : 1800
        }
        set { defaults.set(newValue, forKey: "promptInterval") }
    }

    static var promptIntervalMinutes: Int { Int(promptInterval / 60) }

    static var promptEnabled: Bool {
        get { bool("promptEnabled", default: true) }
        set { defaults.set(newValue, forKey: "promptEnabled") }
    }

    static var workHoursEnabled: Bool {
        get { bool("workHoursEnabled", default: true) }
        set { defaults.set(newValue, forKey: "workHoursEnabled") }
    }

    // "weekdays" or "all"
    static var workDaysOption: String {
        get { defaults.string(forKey: "workDaysOption") ?? "weekdays" }
        set { defaults.set(newValue, forKey: "workDaysOption") }
    }

    static var workStartHour: Int {
        get { int("workStartHour", default: 9) }
        set { defaults.set(newValue, forKey: "workStartHour") }
    }

    static var workStartMinute: Int {
        get { int("workStartMinute", default: 0) }
        set { defaults.set(newValue, forKey: "workStartMinute") }
    }

    static var workEndHour: Int {
        get { int("workEndHour", default: 18) }
        set { defaults.set(newValue, forKey: "workEndHour") }
    }

    static var workEndMinute: Int {
        get { int("workEndMinute", default: 0) }
        set { defaults.set(newValue, forKey: "workEndMinute") }
    }

    // Activities pinned among the prompt's quick picks
    static var pinnedActivities: [String] {
        get { defaults.stringArray(forKey: "pinnedActivities") ?? [] }
        set { defaults.set(newValue, forKey: "pinnedActivities") }
    }

    static var overtimeUntil: Date? {
        get {
            let ts = defaults.double(forKey: "overtimeUntil")
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }
        set {
            if let date = newValue {
                defaults.set(date.timeIntervalSince1970, forKey: "overtimeUntil")
            } else {
                defaults.removeObject(forKey: "overtimeUntil")
            }
        }
    }
}

extension Notification.Name {
    static let lastEntryChanged = Notification.Name("LastEntryChanged")
    static let settingsChanged = Notification.Name("SettingsChanged")
}
