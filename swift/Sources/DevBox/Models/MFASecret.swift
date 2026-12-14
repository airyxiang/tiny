import Foundation

struct MFASecret: Identifiable, Hashable {
    var id: Int64
    var name: String
    var secret: String
    var issuer: String?
}
