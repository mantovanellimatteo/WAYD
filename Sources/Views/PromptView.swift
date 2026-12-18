import SwiftUI
import AppKit

struct AutocompleteTextField: NSViewRepresentable {
    @Binding var text: String
    // What the user actually typed (without the inline completion)
    @Binding var typedText: String
    @Binding var selectedIndex: Int?
    var placeholder: String
    // Inline completion for what was typed: always the first suggestion of the list,
    // asked live to the view model (not a snapshot from the last render)
    var completion: (String) -> String?
    var onMoveDown: () -> Void
    var onMoveUp: () -> Void

    class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AutocompleteTextField
        var isCompleting = false
        var isDeleting = false

        init(_ parent: AutocompleteTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let textField = obj.object as? NSTextField else { return }
            let currentText = textField.stringValue

            parent.text = currentText
            parent.typedText = currentText

            // Reset selection because the user is typing manually
            parent.selectedIndex = nil

            if isDeleting {
                isDeleting = false
                return
            }

            guard let editor = textField.currentEditor() else { return }
            let selection = editor.selectedRange
            // NSRange uses UTF-16 offsets, not Character counts (emoji/accents differ)
            let isAtEnd = selection.location == (currentText as NSString).length

            if isAtEnd && !isCompleting {
                let typed = currentText
                if let match = parent.completion(typed),
                   match.lowercased().hasPrefix(typed.lowercased()), match.count > typed.count {
                    isCompleting = true
                    DispatchQueue.main.async {
                        textField.stringValue = match
                        self.parent.text = match

                        if let editor = textField.currentEditor() {
                            let typedLength = (typed as NSString).length
                            let completedRange = NSRange(location: typedLength, length: (match as NSString).length - typedLength)
                            editor.selectedRange = completedRange
                        }
                        self.isCompleting = false
                    }
                }
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.deleteBackward(_:)) ||
               commandSelector == #selector(NSResponder.deleteForward(_:)) {
                isDeleting = true
            } else if commandSelector == #selector(NSResponder.moveDown(_:)) {
                parent.onMoveDown()
                return true // Handled: don't move cursor
            } else if commandSelector == #selector(NSResponder.moveUp(_:)) {
                parent.onMoveUp()
                return true // Handled: don't move cursor
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let textField = NSTextField()
        textField.placeholderString = placeholder
        textField.delegate = context.coordinator
        textField.isBezeled = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = .systemFont(ofSize: NSFont.systemFontSize)

        // Trigger focus
        DispatchQueue.main.async {
            textField.window?.makeFirstResponder(textField)
        }

        return textField
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
            // Text chosen from the suggestions (arrow keys / click): highlight the
            // part after what was typed, so typing again replaces it
            if let editor = nsView.currentEditor() {
                let typedLength = (typedText as NSString).length
                let fullLength = (text as NSString).length
                if text.lowercased().hasPrefix(typedText.lowercased()) && fullLength >= typedLength {
                    editor.selectedRange = NSRange(location: typedLength, length: fullLength - typedLength)
                } else {
                    editor.selectedRange = NSRange(location: fullLength, length: 0)
                }
            }
        }
    }
}

class PromptViewModel: ObservableObject {
    @Published var activityText: String = ""
    @Published var typedText: String = ""
    @Published var selectedSuggestionIndex: Int? = nil

    // Past activities, most used first (frequency weighted by how recent)
    @Published private(set) var rankedActivities: [String] = []
    @Published private(set) var lastActivity: String?
    @Published private(set) var pinned: [String] = Prefs.pinnedActivities

    static let quickPickCount = 6

    init(initialText: String = "") {
        self.activityText = initialText
        self.typedText = initialText
    }

    func loadPastActivities() {
        let entries = LogManager.shared.loadEntries()
        let now = Date()

        // "Frecency": each use counts 1, fading with age (a week old counts 1/2)
        var scores: [String: Double] = [:]
        for entry in entries {
            let activity = entry.activity.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !activity.isEmpty else { continue }
            let ageDays = entry.parsedDate.map { max(0, now.timeIntervalSince($0) / 86400) } ?? 365
            scores[activity, default: 0] += 1 / (1 + ageDays / 7)
        }
        rankedActivities = scores.sorted { $0.value > $1.value }.map { $0.key }
        lastActivity = entries.last?.activity.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Suggestions under the field

    private static let tagOnlyRegex = try! NSRegularExpression(pattern: "^#[\\p{L}\\p{N}_-]+\\s*$")

    private static func isTagOnly(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return tagOnlyRegex.firstMatch(in: trimmed, range: range) != nil
    }

    // Only a known #tag typed (a client): the suggestions are what has been done for it
    var typedTag: String? {
        let typed = typedText.trimmingCharacters(in: .whitespaces)
        guard PromptViewModel.isTagOnly(typed), !activities(forTag: typed.lowercased()).isEmpty else { return nil }
        return typed
    }

    var suggestions: [String] { suggestions(for: typedText) }

    func suggestions(for typed: String) -> [String] {
        let trimmed = typed.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // A complete, known tag: its activities. A partial one ("#cli"): normal prefix match
        if PromptViewModel.isTagOnly(typed) {
            let forTag = activities(forTag: trimmed)
            if !forTag.isEmpty { return forTag }
        }

        // A bare client tag says nothing about the work: never suggest it
        return rankedActivities.filter { activity in
            let actLower = activity.lowercased()
            return actLower.hasPrefix(trimmed) && actLower != trimmed && !PromptViewModel.isTagOnly(activity)
        }
        .prefix(3)
        .map { $0 }
    }

    // Past activities with this tag, rewritten as "#tag rest" so they all start
    // with what was typed (inline completion and Enter stay consistent)
    private func activities(forTag tagLower: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for activity in rankedActivities {
            let entryTags = LogEntry(date: "", time: "", activity: activity).tags
            guard let tag = entryTags.first(where: { $0.lowercased() == tagLower }) else { continue }
            let rest = activity
                .replacingOccurrences(of: tag, with: "")
                .split(separator: " ", omittingEmptySubsequences: true)
                .joined(separator: " ")
            guard !rest.isEmpty else { continue }
            let suggestion = "\(tag) \(rest)"
            if seen.insert(suggestion.lowercased()).inserted {
                result.append(suggestion)
            }
            if result.count == 5 { break }
        }
        return result
    }

    // With no explicit choice the first suggestion is the active one
    // (it is the inline completion, and Enter saves it)
    var activeSuggestionIndex: Int { selectedSuggestionIndex ?? 0 }

    func selectNextSuggestion() {
        let currentSuggestions = suggestions
        guard !currentSuggestions.isEmpty else { return }
        let nextIndex = min(activeSuggestionIndex + 1, currentSuggestions.count - 1)
        selectedSuggestionIndex = nextIndex
        activityText = currentSuggestions[nextIndex]
    }

    func selectPreviousSuggestion() {
        let currentSuggestions = suggestions
        guard !currentSuggestions.isEmpty else { return }
        let prevIndex = max(activeSuggestionIndex - 1, 0)
        selectedSuggestionIndex = prevIndex
        activityText = currentSuggestions[prevIndex]
    }

    // MARK: Quick picks (right column)

    // Pinned first, then the most used; the last activity has its own "Continuo" button
    var quickPicks: [String] {
        var result = pinned
        for activity in rankedActivities where result.count < PromptViewModel.quickPickCount {
            if activity != lastActivity && !result.contains(activity) && !PromptViewModel.isTagOnly(activity) {
                result.append(activity)
            }
        }
        return Array(result.prefix(PromptViewModel.quickPickCount))
    }

    func isPinned(_ activity: String) -> Bool { pinned.contains(activity) }

    func togglePin(_ activity: String) {
        if let index = pinned.firstIndex(of: activity) {
            pinned.remove(at: index)
        } else {
            pinned.append(activity)
        }
        Prefs.pinnedActivities = pinned
    }
}

struct PromptView: View {
    @StateObject private var vm: PromptViewModel

    var title: String
    var subtitle: String?
    var cancelTitle: String
    // "Continuo" and the quick picks column: off when editing an existing entry
    var showQuickPicks: Bool
    var onSave: (String) -> Void
    var onCancel: () -> Void

    init(title: String = "Cosa stai facendo?", subtitle: String? = nil, cancelTitle: String = "Annulla",
         initialText: String = "", showQuickPicks: Bool = true,
         onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.cancelTitle = cancelTitle
        self.showQuickPicks = showQuickPicks
        self._vm = StateObject(wrappedValue: PromptViewModel(initialText: initialText))
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var isFieldEmpty: Bool {
        vm.activityText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var continueActivity: String? {
        showQuickPicks ? vm.lastActivity : nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            mainColumn
                .padding(20)
                .frame(width: 360)

            if showQuickPicks && !vm.quickPicks.isEmpty {
                Divider()
                quickPicksColumn
                    .padding(.vertical, 20)
                    .padding(.horizontal, 12)
                    .frame(width: 210)
            }
        }
        // Grows in height when suggestions are shown (the window follows)
        .frame(minHeight: 200)
        .onAppear {
            vm.loadPastActivities()
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.system(.title3, design: .rounded))
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let subtitle = subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                // Using our native AppKit text field with autocomplete
                AutocompleteTextField(
                    text: $vm.activityText,
                    typedText: $vm.typedText,
                    selectedIndex: $vm.selectedSuggestionIndex,
                    placeholder: continueActivity != nil ? "Sto lavorando a... (Invio = continuo)" : "Sto lavorando a...",
                    completion: { [vm] typed in vm.suggestions(for: typed).first },
                    onMoveDown: {
                        vm.selectNextSuggestion()
                    },
                    onMoveUp: {
                        vm.selectPreviousSuggestion()
                    }
                )
                .frame(height: 22)
                .padding(10)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor.opacity(0.3), lineWidth: 1.5)
                )

                // Only a client #tag typed: ask what is being done for it
                if let tag = vm.typedTag, !vm.suggestions.isEmpty {
                    Text("Cosa stai facendo per \(tag)?")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }

                // Dynamic autocomplete suggestions
                if !vm.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<vm.suggestions.count, id: \.self) { index in
                            let suggestion = vm.suggestions[index]
                            let isSelected = vm.activeSuggestionIndex == index

                            Button(action: {
                                vm.selectedSuggestionIndex = index
                                vm.activityText = suggestion
                            }) {
                                HStack {
                                    Image(systemName: "arrow.uturn.left")
                                        .font(.caption)
                                        .foregroundColor(isSelected ? .accentColor : .secondary)
                                    Text(suggestion)
                                        .font(.system(.subheadline, design: .rounded))
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .foregroundColor(isSelected ? .accentColor : .secondary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .background(isSelected ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08))
                                .cornerRadius(4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .transition(.opacity)
                }
            }

            // Same as the previous prompt: one keystroke
            if let last = continueActivity {
                Button(action: { onSave(last) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("Continuo: \(last)")
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                        Text("⌘↩")
                            .foregroundColor(.secondary)
                    }
                    .font(.system(.subheadline, design: .rounded))
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Registra di nuovo l'ultima attività")
            }

            Spacer(minLength: 8)

            HStack(spacing: 12) {
                Button(cancelTitle) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(isFieldEmpty && continueActivity != nil ? "Continuo" : "Salva") {
                    saveAndClose()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(isFieldEmpty && continueActivity == nil)
            }
        }
    }

    private var quickPicksColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Voci rapide")
                .font(.system(.caption, design: .rounded))
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .padding(.bottom, 4)

            ForEach(Array(vm.quickPicks.enumerated()), id: \.element) { index, activity in
                Button(action: { onSave(activity) }) {
                    HStack(spacing: 6) {
                        Text("⌘\(index + 1)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.secondary)
                        if vm.isPinned(activity) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundColor(.orange)
                        }
                        Text(activity)
                            .font(.system(.subheadline, design: .rounded))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 6)
                    .background(Color.secondary.opacity(0.08))
                    .cornerRadius(5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .help(activity)
                .contextMenu {
                    Button(vm.isPinned(activity) ? "Rimuovi dalle voci fisse" : "Fissa tra le voci rapide") {
                        vm.togglePin(activity)
                    }
                }
            }

            Text("Clic destro per fissare una voce")
                .font(.system(size: 10))
                .foregroundColor(.secondary.opacity(0.7))
                .padding(.top, 4)
        }
    }

    private func saveAndClose() {
        let trimmed = vm.activityText.trimmingCharacters(in: .whitespacesAndNewlines)

        // Empty field: Enter continues the previous activity
        if trimmed.isEmpty {
            if let last = continueActivity {
                onSave(last)
            }
            return
        }

        var finalActivity = trimmed
        let suggestions = vm.suggestions
        if !suggestions.isEmpty {
            if let index = vm.selectedSuggestionIndex, index >= 0 && index < suggestions.count {
                finalActivity = suggestions[index]
            } else if vm.selectedSuggestionIndex == nil {
                // If there's an exact suggestion matching prefix, let's use it
                finalActivity = suggestions[0]
            }
        }

        let finalTrimmed = finalActivity.trimmingCharacters(in: .whitespacesAndNewlines)
        if !finalTrimmed.isEmpty {
            onSave(finalTrimmed)
        }
    }
}
