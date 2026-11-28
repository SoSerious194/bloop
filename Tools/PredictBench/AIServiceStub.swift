// The benchmark builds AIPredictor without the rest of the app. This stands in for
// Shared/AIService.swift, which pulls in web search and other app code.
import FoundationModels

enum AIService {
    enum Support: Equatable { case available, needsSetup(String), unsupported }
    static var support: Support { SystemLanguageModel.default.isAvailable ? .available : .unsupported }
}
