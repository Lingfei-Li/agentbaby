import CoreText
import SwiftUI

// Static 500 and 700 instances from prototype/fonts. These are the embedded PostScript names.
enum CareTypography {
    static let medium = "NunitoExtraLight-Medium"
    static let bold = "NunitoExtraLight-Bold"
    static let body = Font.custom(medium, size: 17, relativeTo: .body)
    static let headline = Font.custom(bold, size: 17, relativeTo: .headline)
    static let subheadlineBold = Font.custom(bold, size: 15, relativeTo: .subheadline)
    static let footnote = Font.custom(medium, size: 13, relativeTo: .footnote)
    static let caption = Font.custom(medium, size: 12, relativeTo: .caption)
    static let captionBold = Font.custom(bold, size: 12, relativeTo: .caption)
    static let caption2 = Font.custom(medium, size: 11, relativeTo: .caption2)
    static let title = Font.custom(bold, size: 28, relativeTo: .title)
    static let title2 = Font.custom(bold, size: 22, relativeTo: .title2)
    static let largeTitle = Font.custom(bold, size: 34, relativeTo: .largeTitle)

    static func install() {
        for name in [medium, bold] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        func attributes(_ face: String, size: CGFloat, style: UIFont.TextStyle) -> [NSAttributedString.Key: Any] {
            guard let font = UIFont(name: face, size: size) else { return [:] }
            return [.font: UIFontMetrics(forTextStyle: style).scaledFont(for: font)]
        }

        let navigation = UINavigationBar.appearance()
        navigation.titleTextAttributes = attributes(bold, size: 17, style: .headline)
        navigation.largeTitleTextAttributes = attributes(bold, size: 34, style: .largeTitle)
        let segment = UISegmentedControl.appearance()
        segment.setTitleTextAttributes(attributes(medium, size: 13, style: .footnote), for: .normal)
        segment.setTitleTextAttributes(attributes(bold, size: 13, style: .footnote), for: .selected)
        UIBarButtonItem.appearance().setTitleTextAttributes(attributes(medium, size: 17, style: .body), for: .normal)

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            for (state, name) in [(layout.normal, medium), (layout.selected, bold)] {
                state.titleTextAttributes = attributes(name, size: 11, style: .caption2)
            }
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

enum CareReviewPalette {
    static let ink = Color(red: 23 / 255, green: 56 / 255, blue: 44 / 255)
    static let secondary = Color(red: 65 / 255, green: 78 / 255, blue: 68 / 255)
    static let error = Color(red: 150 / 255, green: 47 / 255, blue: 37 / 255)
}

struct CareReviewStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(CareReviewPalette.ink)
            .tint(CareReviewPalette.ink)
            .environment(\.colorScheme, .light)
    }
}

struct BottleDetailsButton: View {
    @Binding var entry: CareEntry
    @State private var editing = false

    var body: some View {
        Button("More details") { editing = true }.frame(minHeight: 48)
            .sheet(isPresented: $editing) {
                BottleDetails(entry: entry) { milk, offered, unit, notes in
                    if entry.milk != milk { entry.milkIsCustom = milk == nil ? nil : true }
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
    let originalMilk: String?
    let displayedMilk: String
    let save: (String?, Decimal?, BottleUnit?, String?) -> Void

    init(entry: CareEntry, save: @escaping (String?, Decimal?, BottleUnit?, String?) -> Void) {
        originalMilk = entry.milk
        displayedMilk = entry.displayMilk ?? ""
        _milk = State(initialValue: displayedMilk)
        _offered = State(initialValue: entry.amountOffered.map { AppLocalization.number($0, grouping: false) } ?? "")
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
                if invalid { Text("Enter an amount greater than zero.").foregroundStyle(CareReviewPalette.error) }
            }
            .modifier(CareReviewStyle())
            .navigationTitle("More details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.frame(minWidth: 48, minHeight: 48) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let amount = AppLocalization.decimal(offered)
                        guard offered.isEmpty || (amount ?? 0) > 0 else { invalid = true; return }
                        let savedMilk = milk == displayedMilk ? originalMilk : (milk.isEmpty ? nil : milk)
                        save(savedMilk, amount, amount == nil ? nil : unit, notes.isEmpty ? nil : notes)
                        dismiss()
                    }.frame(minWidth: 48, minHeight: 48)
                }
            }
        }
    }
}
