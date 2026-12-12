import SwiftUI

struct CaptureOffer: Identifiable {
    let id = UUID()
    let kind: CareKind
    var time = Date()

    var message: LocalizedStringResource {
        kind == .bottle ? "I spotted a bottle. Did I just have a feed?" : "I spotted a diaper. Did I just have a change?"
    }
    var action: LocalizedStringResource {
        kind == .bottle ? "Log a feed" : "Log a change"
    }
}

struct CaptureReview: View {
    @State private var entry: CareEntry
    @State private var amount = ""
    @State private var problem: LocalizedStringResource?
    let save: (CareEntry) throws -> Void
    let discard: () -> Void

    init(offer: CaptureOffer, save: @escaping (CareEntry) throws -> Void, discard: @escaping () -> Void) {
        _entry = State(initialValue: CareEntry(kind: offer.kind, date: offer.time))
        self.save = save
        self.discard = discard
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.kind == .bottle ? "Log a bottle feed?" : "Log a diaper change?").font(CareTypography.headline)
            DatePicker("Occurred", selection: $entry.date).frame(minHeight: 48)
            if entry.kind == .bottle {
                Text("Amount consumed").font(CareTypography.captionBold)
                TextField("Amount (optional)", text: $amount,
                          prompt: Text("Optional").foregroundStyle(CareReviewPalette.secondary))
                    .accessibilityLabel("Amount (optional)")
                    .keyboardType(.decimalPad).monospacedDigit().textFieldStyle(.roundedBorder).frame(minHeight: 48)
                Picker("Unit", selection: $entry.unit) {
                    ForEach(BottleUnit.allCases) { Text($0.rawValue).tag($0) }
                }.frame(minHeight: 48)
                BottleDetailsButton(entry: $entry)
            } else {
                Picker("Diaper type", selection: $entry.diaper) {
                    ForEach(CareEntry.Diaper.allCases) { Text($0.label).tag($0) }
                }.frame(minHeight: 48)
            }
            if let problem { Text(problem).foregroundStyle(CareReviewPalette.error) }
            Button {
                if !amount.isEmpty {
                    guard let value = try? Decimal(amount, format: .number, lenient: false), value > 0 else {
                        problem = "Enter an amount greater than zero."
                        return
                    }
                    entry.amount = value
                } else { entry.amount = nil }
                do { try save(entry) } catch { problem = "Couldn’t save. Your draft is still here." }
            } label: {
                Text(entry.kind == .bottle ? "Save feed" : "Save change").frame(maxWidth: .infinity, minHeight: 48)
            }.buttonStyle(.borderedProminent)
            Button(action: discard) { Text("Discard").frame(minWidth: 48, minHeight: 48) }
        }
        .padding()
        .modifier(TrackBubbleSurface())
        .modifier(CareReviewStyle())
    }
}
