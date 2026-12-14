import Foundation

extension AppState {
    /// Validates the tag then stores history item `itemID` as a favorite. Returns the validation outcome.
    @discardableResult
    func addFavorite(itemID: Int64, tag: String) -> FavoriteTag.Validation {
        let result = FavoriteTag.validate(tag)
        guard case .valid(let value) = result else { return result }
        try? database.addFavorite(from: itemID, tags: [value])
        reloadFavorites()
        return result
    }

    @discardableResult
    func renameFavorite(_ item: ClipboardItem, to tag: String) -> FavoriteTag.Validation {
        let result = FavoriteTag.validate(tag)
        guard case .valid(let value) = result else { return result }
        try? database.updateFavoriteTags(item.id, tags: [value])
        reloadFavorites()
        return result
    }

    func removeFavoriteItem(_ item: ClipboardItem) {
        try? database.removeFavorite(item.id)
        if selectedFavoriteID == item.id { selectedFavoriteID = nil }
        reloadFavorites()
    }
}
