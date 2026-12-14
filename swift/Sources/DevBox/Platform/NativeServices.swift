import AppKit
import Foundation
import Vision
import Translation

enum NativeServices {
    static func recognizeText(from image: NSImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let data = bitmap.representation(using: .png, properties: [:]) else { completion(.success("")); return }
        let request = VNRecognizeTextRequest { request, error in
            if let error { completion(.failure(error)); return }
            let lines = (request.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string }
            completion(.success(lines.joined(separator: "\n")))
        }
        request.recognitionLevel = .accurate; request.recognitionLanguages = ["zh-Hans", "en-US"]; request.usesLanguageCorrection = true
        DispatchQueue.global(qos: .userInitiated).async { do { try VNImageRequestHandler(data: data).perform([request]) } catch { completion(.failure(error)) } }
    }
}
