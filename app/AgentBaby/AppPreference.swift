import Foundation

enum AppPreference: String, CaseIterable {
    case cameraPaused
    case nightAppearance
    case showSuggestions

    var defaultValue: Bool { self == .showSuggestions || self == .nightAppearance }

    static let llmInferenceModel = "llm_inference_model"

    enum LLMInferenceModel: String, CaseIterable {
        case localSmolLM2 = "local_smollm2-360m-instruct"
        case apiDeepSeek = "api_deepseek_v4.1_flash"
        case apiKimi = "api_kimi_k3.1_pro"

        var label: LocalizedStringResource {
            switch self {
            case .localSmolLM2: "Local · SmolLM2-360M-Instruct"
            case .apiDeepSeek: "API · DeepSeek V4.1 Flash"
            case .apiKimi: "API · Kimi K3.1 Pro"
            }
        }
    }
}
