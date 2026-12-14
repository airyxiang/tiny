import Foundation
import Vision

struct OCRResult: Equatable {
    var text: String
    var engine: String
    var engineVersion: String
}

protocol ImageTextRecognizing: Sendable {
    func recognize(png: Data) async throws -> OCRResult
}

enum OCRError: LocalizedError {
    case emptyData
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .emptyData: "OCR requires non-empty PNG data"
        case .failed(let message): message
        }
    }
}

/// Apple Vision text recognition (ports `core/services/ocr.py::AppleVisionOCRService`).
struct VisionOCRService: ImageTextRecognizing {
    static let engine = "apple-vision"
    static let engineVersion = "recognize-text-revision-3"

    func recognize(png: Data) async throws -> OCRResult {
        guard !png.isEmpty else { throw OCRError.emptyData }
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true
            request.revision = VNRecognizeTextRequestRevision3
            request.automaticallyDetectsLanguage = true

            do {
                try VNImageRequestHandler(data: png, options: [:]).perform([request])
            } catch {
                throw OCRError.failed(error.localizedDescription)
            }
            let text = Self.joinLines(request.results ?? [])
            return OCRResult(text: text, engine: Self.engine, engineVersion: Self.engineVersion)
        }.value
    }

    /// Top-to-bottom, then left-to-right (Vision's origin is bottom-left).
    static func joinLines(_ observations: [VNRecognizedTextObservation]) -> String {
        var lines: [(top: CGFloat, left: CGFloat, text: String)] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let box = observation.boundingBox
            lines.append((-(box.origin.y + box.size.height), box.origin.x, text))
        }
        lines.sort { ($0.top, $0.left) < ($1.top, $1.left) }
        return lines.map(\.text).joined(separator: "\n")
    }
}
