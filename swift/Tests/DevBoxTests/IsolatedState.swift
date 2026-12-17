import AppKit
import XCTest
@testable import DevBox

extension XCTestCase {
    func isolatedDatabase() throws -> Database {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-\(UUID()).db")
        return try Database(path: path, keyStore: ClipboardKeyStore(lookup: { .found(Data(repeating: 17, count: 32)) }, add: { _ in false }))
    }

    @MainActor
    func isolatedState(database: Database) -> AppState {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let state = AppState(database: database, monitor: ClipboardMonitor(board: board))
        state.monitor.stop()
        return state
    }
}
