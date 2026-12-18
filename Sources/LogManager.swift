import Foundation

struct LogEntry: Identifiable, Hashable, Codable {
    let id: UUID
    var date: String
    var time: String
    var activity: String
    // Prompt frequency (minutes) active when the entry was logged: the time it
    // accounts for. nil for entries written before this column existed.
    var intervalMinutes: Int?
    
    init(id: UUID = UUID(), date: String, time: String, activity: String, intervalMinutes: Int? = nil) {
        self.id = id
        self.date = date
        self.time = time
        self.activity = activity
        self.intervalMinutes = intervalMinutes
    }
    
    var csvLine: String {
        let escapedActivity = activity.replacingOccurrences(of: "\"", with: "\"\"")
        let minutesField = intervalMinutes.map { ",\($0)" } ?? ""
        return "\(date),\(time),\"\(escapedActivity)\"\(minutesField)\n"
    }
    
    // Created once: building a DateFormatter per entry made the log window slow
    private static let parseFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = "EEEE d MMMM yyyy HH:mm:ss"
        return formatter
    }()
    
    var parsedDate: Date? {
        // Lowercase to ensure compatibility across locales and manual scripts
        let dateString = "\(date) \(time)".lowercased()
        return LogEntry.parseFormatter.date(from: dateString)
    }
    
    private static let tagRegex = try! NSRegularExpression(pattern: "#[\\p{L}\\p{N}_-]+")
    
    // Tags written in the activity, e.g. "#clienteX Riunione" -> ["#clienteX"]
    var tags: [String] {
        let range = NSRange(activity.startIndex..., in: activity)
        return LogEntry.tagRegex.matches(in: activity, range: range).compactMap {
            Range($0.range, in: activity).map { String(activity[$0]) }
        }
    }
}

class LogManager {
    static let shared = LogManager()
    
    private var logFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("WAYD_log.csv")
    }
    
    private var lastEntryFileURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".last_entry.txt")
    }
    
    // Ensure files exist
    init() {
        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
        }
    }
    
    // Write new activity
    func logActivity(_ activity: String, intervalMinutes: Int) {
        let trimmed = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        let now = Date()
        
        // Formatting date and time separately to match old style
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "it_IT")
        dateFormatter.dateFormat = "EEEE d MMMM yyyy" // e.g. "mercoledì 15 luglio 2026"
        let dateString = dateFormatter.string(from: now).capitalized
        
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"
        let timeString = timeFormatter.string(from: now)
        
        let entry = LogEntry(date: dateString, time: timeString, activity: trimmed, intervalMinutes: intervalMinutes)
        
        // Append to CSV
        appendLine(entry.csvLine)
        
        // Write to last entry
        writeLastEntry(trimmed)
    }
    
    // A line of the log file: a parsed entry, or raw text we could not parse
    // (kept verbatim so rewrites never drop data)
    private enum LogLine {
        case entry(LogEntry)
        case raw(String)
    }
    
    // Read all entries
    func loadEntries() -> [LogEntry] {
        return loadLines().compactMap { line in
            if case .entry(let entry) = line { return entry }
            return nil
        }
    }
    
    private func loadLines() -> [LogLine] {
        guard let data = try? Data(contentsOf: logFileURL) else {
            return []
        }
        
        var lines: [LogLine] = []
        
        // Split data by line endings (0x0A = \n, 0x0D = \r)
        var lineStart = data.startIndex
        while lineStart < data.endIndex {
            var lineEnd = lineStart
            while lineEnd < data.endIndex && data[lineEnd] != 0x0A && data[lineEnd] != 0x0D {
                lineEnd += 1
            }
            
            let lineData = data[lineStart..<lineEnd]
            
            // Decode each line individually with fallbacks
            var lineString = ""
            if let utf8Str = String(data: lineData, encoding: .utf8) {
                lineString = utf8Str
            } else if let latin1Str = String(data: lineData, encoding: .isoLatin1) {
                lineString = latin1Str
            } else if let macOSRomanStr = String(data: lineData, encoding: .macOSRoman) {
                lineString = macOSRomanStr
            } else {
                lineString = String(decoding: lineData, as: UTF8.self)
            }
            
            if let entry = parseLine(lineString) {
                lines.append(.entry(entry))
            } else if !lineString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append(.raw(lineString))
            }
            
            // Advance past newlines
            lineStart = lineEnd
            while lineStart < data.endIndex && (data[lineStart] == 0x0A || data[lineStart] == 0x0D) {
                lineStart += 1
            }
        }
        
        return lines
    }
    
    // Position in `lines` of the entry with the given entry index
    private func lineIndex(ofEntry entryIndex: Int, in lines: [LogLine]) -> Int? {
        guard entryIndex >= 0 else { return nil }
        var count = 0
        for (i, line) in lines.enumerated() {
            if case .entry = line {
                if count == entryIndex { return i }
                count += 1
            }
        }
        return nil
    }
    
    private func writeLines(_ lines: [LogLine]) {
        let content = lines.map { line -> String in
            switch line {
            case .entry(let entry): return entry.csvLine
            case .raw(let text): return text + "\n"
            }
        }.joined()
        try? content.write(to: logFileURL, atomically: true, encoding: .utf8)
    }
    
    private func lastActivity(in lines: [LogLine]) -> String {
        for line in lines.reversed() {
            if case .entry(let entry) = line { return entry.activity }
        }
        return ""
    }
    
    // Rewrite last entry in log and file
    func correctLastEntry(newActivity: String) {
        let trimmed = newActivity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        let count = loadEntries().count
        guard count > 0 else {
            // If empty, just log as new
            logActivity(trimmed, intervalMinutes: Prefs.promptIntervalMinutes)
            return
        }
        updateEntry(at: count - 1, newActivity: trimmed)
    }
    
    // Update a specific entry by its index
    func updateEntry(at index: Int, newActivity: String) {
        let trimmed = newActivity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        var lines = loadLines()
        guard let li = lineIndex(ofEntry: index, in: lines),
              case .entry(var entry) = lines[li] else { return }
        
        entry.activity = trimmed
        lines[li] = .entry(entry)
        writeLines(lines)
        writeLastEntry(lastActivity(in: lines))
    }
    
    // Delete a specific entry by its index
    func deleteEntry(at index: Int) {
        var lines = loadLines()
        guard let li = lineIndex(ofEntry: index, in: lines) else { return }
        
        lines.remove(at: li)
        writeLines(lines)
        writeLastEntry(lastActivity(in: lines))
    }
    
    // Get last entry string
    func getLastEntry() -> String {
        if let content = try? String(contentsOf: lastEntryFileURL, encoding: .utf8) {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }
    
    // Helpers
    private func writeLastEntry(_ text: String) {
        try? text.write(to: lastEntryFileURL, atomically: true, encoding: .utf8)
    }
    
    private func appendLine(_ line: String) {
        if let fileHandle = try? FileHandle(forWritingTo: logFileURL) {
            fileHandle.seekToEndOfFile()
            if let data = line.data(using: .utf8) {
                fileHandle.write(data)
            }
            fileHandle.closeFile()
        } else {
            try? line.write(to: logFileURL, atomically: true, encoding: .utf8)
        }
    }
    
    private func parseLine(_ line: String) -> LogEntry? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        
        // Find first comma
        guard let firstCommaIndex = trimmed.firstIndex(of: ",") else { return nil }
        let datePart = String(trimmed[..<firstCommaIndex])
        
        let afterFirstComma = trimmed[trimmed.index(after: firstCommaIndex)...]
        // Find second comma
        guard let secondCommaIndex = afterFirstComma.firstIndex(of: ",") else { return nil }
        let timePart = String(afterFirstComma[..<secondCommaIndex])
        
        var activityPart = String(afterFirstComma[afterFirstComma.index(after: secondCommaIndex)...])
        
        // Optional trailing minutes column: "activity",30
        var intervalMinutes: Int? = nil
        if activityPart.hasPrefix("\""),
           let lastComma = activityPart.lastIndex(of: ","),
           activityPart[..<lastComma].hasSuffix("\""),
           let minutes = Int(activityPart[activityPart.index(after: lastComma)...]) {
            intervalMinutes = minutes
            activityPart = String(activityPart[..<lastComma])
        }
        
        // Trim surrounding quotes if they exist
        if activityPart.hasPrefix("\"") && activityPart.hasSuffix("\"") {
            activityPart = String(activityPart.dropFirst().dropLast())
        }
        
        let activity = activityPart.replacingOccurrences(of: "\"\"", with: "\"")
        return LogEntry(date: datePart, time: timePart, activity: activity, intervalMinutes: intervalMinutes)
    }
}
