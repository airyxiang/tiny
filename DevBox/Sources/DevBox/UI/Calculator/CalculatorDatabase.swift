import CSQLite
import Foundation

extension Database {
    func imageTextExtraction(hash: String) -> ImageTextExtraction? {
        guard !hash.isEmpty else { return nil }
        var result: ImageTextExtraction?
        try? query(
            "SELECT content_hash,extracted_text,engine,engine_version,updated_at FROM image_text_extractions WHERE content_hash=?",
            bindings: [Self.text(1, hash)]
        ) { row in
            result = ImageTextExtraction(
                contentHash: Self.columnString(row, 0),
                text: Self.columnString(row, 1),
                engine: Self.columnString(row, 2),
                engineVersion: Self.columnString(row, 3),
                updatedAt: Self.parseTimestamp(Self.columnString(row, 4))
            )
        }
        return result
    }

    func saveImageTextExtraction(_ extraction: ImageTextExtraction) {
        _ = try? exec(
            """
            INSERT INTO image_text_extractions(content_hash,extracted_text,engine,engine_version,updated_at)
            VALUES(?,?,?,?,?)
            ON CONFLICT(content_hash) DO UPDATE SET extracted_text=excluded.extracted_text,
              engine=excluded.engine, engine_version=excluded.engine_version, updated_at=excluded.updated_at
            """,
            bindings: [
                Self.text(1, extraction.contentHash), Self.text(2, extraction.text), Self.text(3, extraction.engine),
                Self.text(4, extraction.engineVersion), Self.text(5, Self.formatTimestamp(extraction.updatedAt)),
            ]
        )
    }
}

/// Bridges the database to the language tools model.
final class DatabaseImageTextStore: ImageTextStore {
    private let database: Database
    init(database: Database) { self.database = database }
    func cachedImageText(hash: String) -> ImageTextExtraction? { database.imageTextExtraction(hash: hash) }
    func saveImageText(_ extraction: ImageTextExtraction) { database.saveImageTextExtraction(extraction) }
}
