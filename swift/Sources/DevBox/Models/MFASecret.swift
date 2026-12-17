import Foundation

struct MFASecret: Identifiable, Hashable {
    var id: Int64
    var name: String
    let keychainID: String
    var issuer: String?
}
