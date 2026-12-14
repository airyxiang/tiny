import Foundation

extension Database {
    func updateFavoriteTags(_ id: Int64, tags: [String]) throws {
        let json = String(data: try JSONEncoder().encode(tags), encoding: .utf8) ?? "[]"
        try exec("UPDATE favorite_items SET tags=? WHERE id=?", bindings: [Self.text(1, json), Self.int(2, id)])
    }
}
