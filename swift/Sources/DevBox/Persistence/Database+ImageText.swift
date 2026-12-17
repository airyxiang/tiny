import SQLCipher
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

    private static let imageHashes = """
        SELECT content_hash FROM clipboard_items WHERE content_type='image' AND content_hash IS NOT NULL
        UNION ALL
        SELECT content_hash FROM favorite_items WHERE content_type='image' AND content_hash IS NOT NULL
        """

    // Called inside the same transaction as the deletion.
    func pruneOrphanOCR() throws {
        try execute("DELETE FROM image_text_extractions WHERE content_hash IS NULL OR content_hash='' OR content_hash NOT IN (\(Self.imageHashes))")
    }

    func maintainOCR() throws {
        try transaction {
            // Older images use the same payload-derived fallback as LanguageToolsModel.
            for table in ["clipboard_items", "favorite_items"] {
                let payload = table == "clipboard_items"
                    ? "(SELECT payload FROM clipboard_blobs WHERE item_id=clipboard_items.id)" : "content"
                var updates: [(Int64, String)] = []
                try query("SELECT id,\(payload) FROM \(table) WHERE content_type='image' AND COALESCE(content_hash,'')=''") { row in
                    let content = Self.columnString(row, 1)
                    if !content.isEmpty { updates.append((sqlite3_column_int64(row, 0), AppState.sha256(content))) }
                }
                for (id, hash) in updates {
                    try exec("UPDATE \(table) SET content_hash=? WHERE id=?", bindings: [Self.text(1, hash), Self.int(2, id)])
                }
            }
            try pruneOrphanOCR()
        }
    }

    func saveImageTextExtraction(_ extraction: ImageTextExtraction) {
        guard !extraction.contentHash.isEmpty else { return }
        // A recognition task can finish after the last image was removed.
        _ = try? exec(
            """
            INSERT INTO image_text_extractions(content_hash,extracted_text,engine,engine_version,updated_at)
            SELECT ?1,?2,?3,?4,?5 WHERE ?1 IN (\(Self.imageHashes))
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
