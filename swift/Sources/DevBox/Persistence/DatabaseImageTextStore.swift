/// Bridges the database to the language tools model.
final class DatabaseImageTextStore: ImageTextStore {
    private let database: Database
    init(database: Database) { self.database = database }
    func cachedImageText(hash: String) async -> ImageTextExtraction? {
        database.imageTextExtraction(hash: hash)
    }
    func saveImageText(_ extraction: ImageTextExtraction) async {
        database.saveImageTextExtraction(extraction)
    }
}
