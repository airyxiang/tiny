import Foundation

protocol ExternalTextEditing: AnyObject {
    var isInstalled: Bool { get }
    func open(text: String) throws
}

/// Opens a snapshot of the editor text in SubEthaEdit (ports `CalculatorWidget.open_in_external_editor`).
final class SubEthaEditLauncher: ExternalTextEditing {
    static let appPath = "/Applications/SubEthaEdit.app"

    struct LaunchError: LocalizedError {
        var errorDescription: String? { "open exited with a non-zero status" }
    }

    var isInstalled: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: Self.appPath, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// `.json` when the whole text parses to an object or array, otherwise `.txt`.
    static func suffix(for text: String) -> String {
        switch JSONParser.parseDocument(Array(text.unicodeScalars)) {
        case .object, .array: ".json"
        default: ".txt"
        }
    }

    func open(text: String) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("devbox-editor-\(UUID().uuidString.prefix(8))\(Self.suffix(for: text))")
        try text.write(to: url, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", Self.appPath, url.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LaunchError() }
    }
}
