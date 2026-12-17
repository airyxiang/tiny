import Foundation

struct BuildInfo {
    let version: String
    let stamp: String
    var label: String { "Tiny \(version) · \(stamp)" }

    // Cache the running build even if the app bundle is later replaced.
    static let current: BuildInfo = {
        let bundle = Bundle.main
        let stamp = bundle.url(forResource: "TinyBuild", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let date = try? bundle.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return BuildInfo(version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
                         stamp: stamp ?? date?.formatted(date: .numeric, time: .standard) ?? "local")
    }()
}
