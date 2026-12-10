import CoreText
import SwiftUI

// Static 500 and 700 instances from prototype/fonts. These are the embedded PostScript names.
enum CareTypography {
    static let medium = "NunitoExtraLight-Medium"
    static let bold = "NunitoExtraLight-Bold"
    static let chat = Font.custom(medium, size: 17, relativeTo: .body)

    static func install() {
        for name in [medium, bold] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            for (state, name) in [(layout.normal, medium), (layout.selected, bold)] {
                if let font = UIFont(name: name, size: 11) { state.titleTextAttributes = [.font: font] }
            }
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    static func message(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        result.font = chat
        for match in text.matches(of: /(?i)\b\d+(?:[.,]\d+)?\s*(?:ml|l|fl oz|oz|kg|g|lbs?|cm|mm|minutes?|mins?|hours?|hrs?)\b/) {
            if let range = Range(match.range, in: result) {
                result[range].font = .body.monospacedDigit()
            }
        }
        return result
    }
}

struct BottleDetailsButton: View {
    @Binding var entry: CareEntry
    @State private var editing = false

    var body: some View {
        Button("More details") { editing = true }.frame(minHeight: 48)
            .sheet(isPresented: $editing) {
                BottleDetails(entry: entry) { milk, offered, unit, notes in
                    entry.milk = milk
                    entry.amountOffered = offered
                    entry.offeredUnit = unit
                    entry.notes = notes
                }
            }
    }
}

private struct BottleDetails: View {
    @Environment(\.dismiss) private var dismiss
    @State private var milk: String
    @State private var offered: String
    @State private var notes: String
    @State private var invalid = false
    let unit: BottleUnit
    let save: (String?, Decimal?, BottleUnit?, String?) -> Void

    init(entry: CareEntry, save: @escaping (String?, Decimal?, BottleUnit?, String?) -> Void) {
        _milk = State(initialValue: entry.milk ?? "")
        _offered = State(initialValue: entry.amountOffered?.formatted(.number.grouping(.never)) ?? "")
        _notes = State(initialValue: entry.notes ?? "")
        unit = entry.offeredUnit ?? entry.unit
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Milk type", text: $milk).frame(minHeight: 48)
                TextField("Amount offered (\(unit.rawValue))", text: $offered)
                    .keyboardType(.decimalPad).monospacedDigit().frame(minHeight: 48)
                TextField("Notes", text: $notes, axis: .vertical).frame(minHeight: 48)
                if invalid { Text("Enter an amount greater than zero.") }
            }
            .navigationTitle("More details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.frame(minWidth: 48, minHeight: 48) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let amount = try? Decimal(offered, format: .number, lenient: false)
                        guard offered.isEmpty || (amount ?? 0) > 0 else { invalid = true; return }
                        save(milk.isEmpty ? nil : milk, amount, amount == nil ? nil : unit, notes.isEmpty ? nil : notes)
                        dismiss()
                    }.frame(minWidth: 48, minHeight: 48)
                }
            }
        }
    }
}
