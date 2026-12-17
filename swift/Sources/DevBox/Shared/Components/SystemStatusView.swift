import SwiftUI

struct SystemStatusView: View {
    let visible: Bool
    @State private var status = SystemStatus()

    var body: some View {
        HStack(spacing: 12) {
            metric("CPU", status.cpuPercent.map { "\($0)%" }, width: 32,
                   color: usageColor(status.cpuPercent, critical: 95))
            metric("MEM", status.usedGB.map { String(format: "%.1f/%.0f GB", $0, status.totalGB) },
                   width: 86, color: usageColor(status.usedGB.map { Int(100 * $0 / status.totalGB) }, critical: 90))
            metric("SSD", status.freeGB.map { String(format: "%.0f GB", $0) }, width: 56,
                   color: diskColor)
                .help(UIStrings.text("系统盘剩余空间", "Available system disk space"))
            metric("↓", Self.speed(status.download), width: 68)
            metric("↑", Self.speed(status.upload), width: 68)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .task(id: visible) {
            guard visible else { return }
            let sampler = SystemStatusSampler()
            while !Task.isCancelled {
                let sample = await sampler.sample()
                guard !Task.isCancelled else { return }
                status = sample
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func metric(_ label: String, _ value: String?, width: CGFloat, color: Color = Theme.ink) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            Text(value ?? "—").font(.system(size: 12, design: .monospaced))
                .foregroundStyle(color).frame(width: width, alignment: .leading)
        }
    }

    private func usageColor(_ percent: Int?, critical: Int) -> Color {
        guard let percent else { return Theme.ink }
        return percent >= critical ? Theme.danger : percent >= 80 ? Theme.warning : Theme.ink
    }

    private var diskColor: Color {
        guard let free = status.freeGB else { return Theme.ink }
        return free <= 20 ? Theme.danger : free <= 50 ? Theme.warning : Theme.ink
    }

    static func speed(_ bytes: Double?) -> String? {
        guard let bytes else { return nil }
        switch bytes {
        case ..<1_000: return String(format: "%.0f B/s", bytes)
        case ..<1_000_000: return String(format: "%.0f KB/s", bytes / 1e3)
        case ..<1_000_000_000: return String(format: "%.1f MB/s", bytes / 1e6)
        default: return String(format: "%.1f GB/s", bytes / 1e9)
        }
    }
}
