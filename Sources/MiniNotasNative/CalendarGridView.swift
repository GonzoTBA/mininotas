import SwiftUI

struct CalendarGridView: View {
    @Binding var selectedDate: Date
    @State private var displayedMonth: Date

    private let calendar = Calendar.autoupdatingCurrent
    private let columns = Array(repeating: GridItem(.flexible(minimum: 24), spacing: 4), count: 7)

    init(selectedDate: Binding<Date>) {
        _selectedDate = selectedDate
        _displayedMonth = State(initialValue: selectedDate.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { changeMonth(by: -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                Spacer()
                Text(monthTitle).font(.headline)
                Spacer()
                Button { changeMonth(by: 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol).font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                    if let date {
                        Button { selectedDate = date } label: {
                            Text(String(calendar.component(.day, from: date)))
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(calendar.isDate(date, inSameDayAs: selectedDate) ? Color.accentColor : .clear)
                                .foregroundStyle(calendar.isDate(date, inSameDayAs: selectedDate) ? Color.white : Color.primary)
                                .clipShape(Circle())
                                .overlay {
                                    if calendar.isDateInToday(date), !calendar.isDate(date, inSameDayAs: selectedDate) {
                                        Circle().stroke(Color.accentColor, lineWidth: 1)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(GermanDate.display(date))
                    } else {
                        Color.clear.frame(minHeight: 28)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: selectedDate) { displayedMonth = selectedDate }
    }

    private var monthTitle: String {
        displayedMonth.formatted(.dateTime.month(.wide).year().locale(Locale.autoupdatingCurrent))
    }

    private var weekdaySymbols: [String] {
        let symbols = DateFormatter().veryShortStandaloneWeekdaySymbols ?? []
        guard !symbols.isEmpty else { return [] }
        let start = max(0, calendar.firstWeekday - 1)
        return Array(symbols[start...] + symbols[..<start])
    }

    private var days: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let dayRange = calendar.range(of: .day, in: .month, for: interval.start) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + dayRange.compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: interval.start)
        }.map(Optional.some)
    }

    private func changeMonth(by amount: Int) {
        if let date = calendar.date(byAdding: .month, value: amount, to: displayedMonth) {
            displayedMonth = date
        }
    }
}
