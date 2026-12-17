import Foundation
import Carbon

protocol ExternalTextEditing: AnyObject {
    var isInstalled: Bool { get }
    func open(text: String) throws
}

/// Opens a snapshot of the editor text in SubEthaEdit (ports `CalculatorWidget.open_in_external_editor`).
final class SubEthaEditLauncher: ExternalTextEditing {
    static let appPath = "/Applications/SubEthaEdit.app"

    struct LaunchError: LocalizedError {
        var errorDescription: String? { "Unable to send text to SubEthaEdit. Check Automation permissions." }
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

    // Pass user text as an Apple event argument, never as script source or argv.
    static let scriptSource = """
        on opensnapshot(payload, jsonMode)
            tell application id "de.codingmonkeys.SubEthaEdit.Mac"
                set targetDoc to make new document
                set contents of targetDoc to payload
                if jsonMode then
                    try
                        set mode of targetDoc to "JSON"
                    end try
                end if
                activate
            end tell
        end opensnapshot
        """

    static func event(for text: String) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
            eventID: AEEventID(kASSubroutineEvent), targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "opensnapshot"), forKeyword: AEKeyword(keyASSubroutineName))
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(NSAppleEventDescriptor(string: text), at: 1)
        arguments.insert(NSAppleEventDescriptor(boolean: suffix(for: text) == ".json"), at: 2)
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    func open(text: String) throws {
        guard isInstalled, let script = NSAppleScript(source: Self.scriptSource) else { throw LaunchError() }
        var error: NSDictionary?
        script.executeAppleEvent(Self.event(for: text), error: &error)
        guard error == nil else { throw LaunchError() }
    }
}
