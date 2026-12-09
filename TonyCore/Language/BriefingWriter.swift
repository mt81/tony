import Foundation

/// Words a request with the language service: one try, one retry, then nil so that the caller shows its fallback.
/// A wording is kept for as long as the request does not change.
public actor BriefingWriter {
    private let service: (any LanguageService)?
    private var cache: [AnyHashable: String?] = [:]

    /// Without a service there is never a wording.
    public init(service: (any LanguageService)?) {
        self.service = service
    }

    /// The model's wording of the request, or nil when it gave no valid one.
    public func wording(for request: some WordingRequest) async -> String? {
        if let cached = cache[request] {
            return cached
        }
        guard let service else { return nil }

        var hasAnswered = false
        for _ in 0..<2 {
            guard let answer = try? await service.wording(instructions: request.instructions, prompt: request.prompt()) else { continue }
            hasAnswered = true
            if let text = request.shown(answer) {
                cache[request] = text
                return text
            }
        }
        // A model that answered twice with something invalid is not asked again for this request.
        // One that could not answer (not downloaded yet, busy) is asked again next time.
        if hasAnswered {
            cache.updateValue(nil, forKey: request)
        }
        return nil
    }
}
