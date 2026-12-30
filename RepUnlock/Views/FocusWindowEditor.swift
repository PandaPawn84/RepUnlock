import SwiftUI

/// Add or edit one set of focus hours: a name, start and end times, and which days.
struct FocusWindowEditor: View {
    @State var window: FocusWindow
    let isNew: Bool
    let onSave: (FocusWindow) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let presets: [(String, String, Int, Int, Set<Int>)] = [
        ("Bedtime", "bed.double.fill", 22 * 60, 7 * 60, Set(1...7)),
        ("School", "backpack.fill", 8 * 60, 15 * 60, Set(2...6)),
        ("Homework", "book.fill", 16 * 60, 18 * 60, Set(2...6)),
        ("Morning", "sunrise.fill", 6 * 60, 9 * 60, Set(1...7)),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    if isNew { presetsRow }
                    nameCard
                    timesCard
                    daysCard
                    if let problem {
                        Banner(symbol: "exclamationmark.triangle.fill", tint: Theme.warning) { Text(problem) }
                    }
                }
                .padding(Theme.Space.l)
            }
            .safeAreaInset(edge: .bottom) {
                Button(isNew ? "Add focus hours" : "Save changes") {
                    onSave(window)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(problem != nil)
                .opacity(problem == nil ? 1 : 0.5)
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
            }
            .appBackground()
            .navigationTitle(isNew ? "New focus hours" : "Edit focus hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Theme.textBody)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// Screen Time needs schedules of at least 15 minutes, and a window needs a day.
    private var problem: String? {
        let length = (window.endMinute - window.startMinute + 24 * 60) % (24 * 60)
        if length < 15 { return "Focus hours need to be at least 15 minutes long." }
        if window.weekdays.isEmpty { return "Pick at least one day." }
        return nil
    }

    private var presetsRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(Self.presets, id: \.0) { name, symbol, start, end, days in
                    Button {
                        withAnimation(.snappy) {
                            window.name = name
                            window.startMinute = start
                            window.endMinute = end
                            window.weekdays = days
                        }
                    } label: {
                        Label(name, systemImage: symbol)
                            .font(Theme.captionBold)
                            .foregroundStyle(window.name == name ? Theme.background : Theme.textPrimary)
                            .padding(.horizontal, Theme.Space.m)
                            .frame(height: 36)
                            .background(window.name == name ? Theme.chalk : Theme.surface, in: Capsule())
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var nameCard: some View {
        Card(padding: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Name").eyebrow()
                TextField("Focus", text: $window.name)
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.textPrimary)
            }
        }
    }

    private var timesCard: some View {
        Card(padding: Theme.Space.l) {
            VStack(spacing: Theme.Space.m) {
                timeRow("Starts", minute: $window.startMinute)
                Divider().overlay(Theme.raised)
                timeRow("Ends", minute: $window.endMinute)
                if window.crossesMidnight {
                    Label("Runs past midnight into the next morning.", systemImage: "moon.stars.fill")
                        .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func timeRow(_ title: String, minute: Binding<Int>) -> some View {
        let date = Binding<Date>(
            get: { Calendar.current.date(byAdding: .minute, value: minute.wrappedValue,
                                         to: Calendar.current.startOfDay(for: .now)) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minute.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
        return DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
            .font(Theme.bodyFont)
            .foregroundStyle(Theme.textPrimary)
    }

    private var daysCard: some View {
        Card(padding: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("Days").eyebrow()
                HStack(spacing: Theme.Space.s) {
                    ForEach(1...7, id: \.self) { day in
                        let on = window.weekdays.contains(day)
                        Button {
                            withAnimation(.snappy) {
                                if on { window.weekdays.remove(day) } else { window.weekdays.insert(day) }
                            }
                        } label: {
                            Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                                .font(Theme.captionBold)
                                .foregroundStyle(on ? Theme.background : Theme.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Theme.chalk : Theme.raised, in: Circle())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                Text("The day it starts on. Overnight hours carry into the next morning.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Text helpers

    static func timeText(_ minute: Int) -> String {
        let date = Calendar.current.date(byAdding: .minute, value: minute, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func daysText(_ days: Set<Int>) -> String {
        if days.count == 7 { return "Every day" }
        if days == Set(2...6) { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        let names = Calendar.current.shortWeekdaySymbols
        return days.sorted().map { names[$0 - 1] }.joined(separator: ", ")
    }
}
