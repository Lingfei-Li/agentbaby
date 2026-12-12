import SwiftUI

enum AppPreference: String {
    case cameraPaused
    case nightAppearance
    case showSuggestions

    var defaultValue: Bool { self == .showSuggestions || self == .nightAppearance }

    static let llmInferenceModel = "llm_inference_model"
    static let toolAgentPreview = "dev_pip_tool_agent"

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

struct ThemePreferencePicker: View {
    @Binding var forest: Bool

    var body: some View {
        Picker("Theme", selection: $forest) {
            Text("Forest").tag(true)
            Text("Dusk").tag(false)
        }
        .pickerStyle(.menu)
        .accessibilityValue(Text(forest ? "Forest" : "Dusk"))
        .frame(minHeight: 48)
    }
}

#if DEBUG
struct InferenceModelPreferencePicker: View {
    @Binding var model: AppPreference.LLMInferenceModel

    var body: some View {
        Picker("LLM inference model", selection: $model) {
            ForEach(AppPreference.LLMInferenceModel.allCases, id: \.self) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.menu)
        .accessibilityValue(Text(model.label))
        .frame(minHeight: 48)
    }
}
#endif
