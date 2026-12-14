import Foundation
import SwiftUI
import Translation

/// In-process Apple Translation: a `.translationTask` host view (see `LanguageToolsPanel`) runs the session.
@MainActor
final class SessionTranslator: ObservableObject, TextTranslating {
    private struct Request {
        let id: UUID
        let text: String
        let continuation: CheckedContinuation<TranslationOutcome, Never>
    }

    @Published var configuration: TranslationSession.Configuration?
    private var pending: Request?
    private var lastPair: (source: String, target: String)?

    func translate(text: String, source: String, target: String) async -> TranslationOutcome {
        let sourceLanguage = Locale.Language(identifier: source)
        let targetLanguage = Locale.Language(identifier: target)
        if await LanguageAvailability().status(from: sourceLanguage, to: targetLanguage) == .unsupported {
            return .unsupported
        }
        if Task.isCancelled { return .cancelled }

        finish(.cancelled)
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = Request(id: id, text: text, continuation: continuation)
                if configuration != nil, let lastPair, lastPair.source == source, lastPair.target == target {
                    configuration?.invalidate()
                } else {
                    configuration = TranslationSession.Configuration(source: sourceLanguage, target: targetLanguage)
                    lastPair = (source, target)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.cancelled, id: id) }
        }
    }

    func run(_ session: TranslationSession) async {
        guard let request = pending else { return }
        do {
            try await session.prepareTranslation()
            let response = try await session.translate(request.text)
            finish(.ok(response.targetText), id: request.id)
        } catch {
            finish(.failed(error.localizedDescription), id: request.id)
        }
    }

    private func finish(_ outcome: TranslationOutcome, id: UUID? = nil) {
        guard let request = pending, id == nil || request.id == id else { return }
        pending = nil
        request.continuation.resume(returning: outcome)
    }
}
