import Darwin
import Foundation
import AppKit
import SwiftUI
import Translation

private struct TranslationRequest: Decodable {
    let requestId: Int
    let operation: String
    let sourceLanguage: String
    let targetLanguage: String
    let text: String
}

private struct TranslationResponse: Encodable {
    let requestId: Int
    let status: String
    let text: String?
    let error: String?
}

@available(macOS 15.0, *)
private struct TranslationHostView: View {
    let request: TranslationRequest
    let completion: (TranslationResponse, Int32) -> Void

    @State private var configuration: TranslationSession.Configuration?
    @State private var started = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DevBox 本地翻译")
                .font(.headline)
            Text("正在准备中英翻译语言包。首次使用时，macOS 可能会请求下载许可。")
                .font(.callout)
                .foregroundStyle(.secondary)
            ProgressView()
                .controlSize(.small)
        }
        .padding(20)
        .frame(width: 360, height: 130)
        .onAppear {
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: request.sourceLanguage),
                target: Locale.Language(identifier: request.targetLanguage)
            )
        }
        .translationTask(configuration) { session in
            guard !started else {
                return
            }
            started = true
            do {
                try await session.prepareTranslation()
                let translated = try await session.translate(request.text)
                completion(
                    TranslationResponse(
                        requestId: request.requestId,
                        status: "ok",
                        text: translated.targetText,
                        error: nil
                    ),
                    0
                )
            } catch {
                completion(
                    TranslationResponse(
                        requestId: request.requestId,
                        status: "error",
                        text: nil,
                        error: error.localizedDescription
                    ),
                    1
                )
            }
        }
    }
}

@main
private struct TranslationHelper {
    static func emit(_ response: TranslationResponse, exitCode: Int32 = 0) -> Never {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(response) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        exit(exitCode)
    }

    static func main() async {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let request: TranslationRequest
        do {
            request = try JSONDecoder().decode(TranslationRequest.self, from: input)
        } catch {
            emit(
                TranslationResponse(
                    requestId: 0,
                    status: "error",
                    text: nil,
                    error: "Invalid request: \(error.localizedDescription)"
                ),
                exitCode: 2
            )
        }

        guard !request.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "empty",
                    text: "",
                    error: nil
                )
            )
        }

        guard request.operation == "translate" else {
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "error",
                    text: nil,
                    error: "Unsupported operation."
                ),
                exitCode: 2
            )
        }

        let source = Locale.Language(identifier: request.sourceLanguage)
        let target = Locale.Language(identifier: request.targetLanguage)
        let availability = LanguageAvailability()
        let status = await availability.status(from: source, to: target)

        switch status {
        case .unsupported:
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "unsupported",
                    text: nil,
                    error: "The selected language pair is unavailable on this Mac."
                )
            )
        case .supported:
            await runInteractiveTranslation(request)
        case .installed:
            if #available(macOS 26.0, *) {
                break
            }
            await runInteractiveTranslation(request)
        @unknown default:
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "error",
                    text: nil,
                    error: "Unknown translation availability status."
                )
            )
        }

        guard #available(macOS 26.0, *) else {
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "unsupported",
                    text: nil,
                    error: "Direct local translation requires macOS 26 in this helper."
                )
            )
        }

        do {
            let session = TranslationSession(installedSource: source, target: target)
            let translated = try await session.translate(request.text)
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "ok",
                    text: translated.targetText,
                    error: nil
                )
            )
        } catch {
            emit(
                TranslationResponse(
                    requestId: request.requestId,
                    status: "error",
                    text: nil,
                    error: error.localizedDescription
                ),
                exitCode: 1
            )
        }
    }

    @MainActor
    static func runInteractiveTranslation(_ request: TranslationRequest) async -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let host = TranslationHostView(
            request: request,
            completion: { response, exitCode in
                emit(response, exitCode: exitCode)
            }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 130),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "DevBox 本地翻译"
        window.contentView = NSHostingView(rootView: host)
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()

        emit(
            TranslationResponse(
                requestId: request.requestId,
                status: "cancelled",
                text: nil,
                error: "Translation preparation was cancelled."
            ),
            exitCode: 1
        )
    }
}
