import SwiftUI

class SettingsViewModel: ObservableObject {
    @Published var workHoursEnabled: Bool {
        didSet {
            Prefs.workHoursEnabled = workHoursEnabled
            notifyChange()
        }
    }
    
    @Published var workDaysOption: String {
        didSet {
            Prefs.workDaysOption = workDaysOption
            notifyChange()
        }
    }
    
    @Published var startDate: Date {
        didSet {
            let hour = Calendar.current.component(.hour, from: startDate)
            let minute = Calendar.current.component(.minute, from: startDate)
            Prefs.workStartHour = hour
            Prefs.workStartMinute = minute
            notifyChange()
        }
    }
    
    @Published var endDate: Date {
        didSet {
            let hour = Calendar.current.component(.hour, from: endDate)
            let minute = Calendar.current.component(.minute, from: endDate)
            Prefs.workEndHour = hour
            Prefs.workEndMinute = minute
            notifyChange()
        }
    }
    
    @Published var promptInterval: TimeInterval {
        didSet {
            Prefs.promptInterval = promptInterval
            notifyChange()
        }
    }
    
    init() {
        self.workHoursEnabled = Prefs.workHoursEnabled
        self.workDaysOption = Prefs.workDaysOption
        self.startDate = SettingsViewModel.dateWith(hour: Prefs.workStartHour, minute: Prefs.workStartMinute)
        self.endDate = SettingsViewModel.dateWith(hour: Prefs.workEndHour, minute: Prefs.workEndMinute)
        self.promptInterval = Prefs.promptInterval
    }
    
    private static func dateWith(hour: Int, minute: Int) -> Date {
        var comp = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comp.hour = hour
        comp.minute = minute
        comp.second = 0
        return Calendar.current.date(from: comp) ?? Date()
    }
    
    private func notifyChange() {
        NotificationCenter.default.post(name: .settingsChanged, object: nil)
    }
}

struct SettingsView: View {
    @StateObject private var vm = SettingsViewModel()
    
    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.checkmark.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Orario di Lavoro & Preferenze")
                        .font(.system(.headline, design: .rounded))
                        .fontWeight(.bold)
                    Text("Configura quando WAYD deve chiederti cosa stai facendo")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.bottom, 4)
            
            Divider()
            
            // Working hours section
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Attiva orario di lavoro", isOn: $vm.workHoursEnabled)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                
                if vm.workHoursEnabled {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Giorni attivi:", selection: $vm.workDaysOption) {
                            Text("Lunedì – Venerdì (Giorni feriali)").tag("weekdays")
                            Text("Tutti i giorni (Inclusi weekend)").tag("all")
                        }
                        .pickerStyle(.menu)
                        
                        HStack(spacing: 20) {
                            HStack(spacing: 6) {
                                Text("Inizio:")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                DatePicker("", selection: $vm.startDate, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }
                            
                            HStack(spacing: 6) {
                                Text("Fine:")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                DatePicker("", selection: $vm.endDate, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }
                            
                            Spacer()
                        }
                        
                        Text("💡 Fuori orario lavorativo WAYD andrà in pausa automaticamente. La sera potrai riattivarlo temporaneamente dal menu.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 18)
                }
            }
            .padding(12)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
            )
            
            // Frequency section
            VStack(alignment: .leading, spacing: 8) {
                Text("Frequenza dei Prompt:")
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.semibold)
                
                Picker("", selection: $vm.promptInterval) {
                    Text("15 Minuti").tag(TimeInterval(900))
                    Text("30 Minuti").tag(TimeInterval(1800))
                    Text("1 Ora").tag(TimeInterval(3600))
                    Text("2 Ore").tag(TimeInterval(7200))
                }
                .pickerStyle(.segmented)
            }
            .padding(12)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
            )
            
            Spacer()
            
            // Bottom actions
            HStack {
                Spacer()
                Button("Chiudi") {
                    DispatchQueue.main.async {
                        NSApp.keyWindow?.close()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 450, height: 400)
    }
}
