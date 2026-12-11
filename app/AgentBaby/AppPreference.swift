import Foundation

enum AppPreference: String, CaseIterable {
    case cameraPaused
    case nightAppearance
    case showSuggestions

    var defaultValue: Bool { self == .showSuggestions || self == .nightAppearance }
}
