import Darwin
import Foundation

struct SystemStatus {
    var cpuPercent: Int?
    var usedGB: Double?
    let totalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    var freeGB: Double?
    var download: Double?
    var upload: Double?
}

actor SystemStatusSampler {
    private var previousCPU: host_cpu_load_info?
    private var previousNetwork: [UInt16: if_data64] = [:]
    private var previousTime: TimeInterval?
    private var nextDiskCheck: TimeInterval = 0
    private var status = SystemStatus()

    func sample() -> SystemStatus {
        let now = ProcessInfo.processInfo.systemUptime
        let cpu = cpuTicks()
        status.cpuPercent = previousCPU.flatMap { before in
            cpu.flatMap { Self.usage(before, $0) }
        }
        previousCPU = cpu
        status.usedGB = memoryUsage()
        if now >= nextDiskCheck {
            let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityKey])
            status.freeGB = disk?.volumeAvailableCapacity.map { Double($0) / 1e9 }
            nextDiskCheck = now + 60
        }

        let network = interfaces()
        status.download = nil
        status.upload = nil
        if let previousTime, now > previousTime {
            for (index, data) in network {
                guard let last = previousNetwork[index],
                      data.ifi_ibytes >= last.ifi_ibytes, data.ifi_obytes >= last.ifi_obytes else { continue }
                status.download = (status.download ?? 0) + Double(data.ifi_ibytes - last.ifi_ibytes) / (now - previousTime)
                status.upload = (status.upload ?? 0) + Double(data.ifi_obytes - last.ifi_obytes) / (now - previousTime)
            }
        }
        previousNetwork = network
        previousTime = now
        return status
    }

    static func usage(_ before: host_cpu_load_info, _ after: host_cpu_load_info) -> Int? {
        let a = before.cpu_ticks, b = after.cpu_ticks
        let busy = Double(b.0 &- a.0) + Double(b.1 &- a.1) + Double(b.3 &- a.3)
        let total = busy + Double(b.2 &- a.2)
        return total > 0 ? Int((100 * busy / total).rounded()) : nil
    }

    private func cpuTicks() -> host_cpu_load_info? {
        var data = host_cpu_load_info()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: data) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &data) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? data : nil
    }

    private func memoryUsage() -> Double? {
        var data = vm_statistics64()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: data) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &data) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // Exclude reclaimable file cache and purgeable pages.
        let pages = max(0, Double(data.internal_page_count) - Double(data.purgeable_count))
            + Double(data.wire_count) + Double(data.compressor_page_count)
        return pages * Double(vm_kernel_page_size) / 1_073_741_824
    }

    private func interfaces() -> [UInt16: if_data64] {
        // Use 64-bit counters on Wi-Fi/Ethernet, excluding tunnel and loopback duplicates.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return [:] }
        return buffer.withUnsafeBytes { bytes in
            var result: [UInt16: if_data64] = [:]
            var offset = 0
            while offset + 4 <= size {
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, offset + length <= size else { break }
                defer { offset += length }
                guard bytes[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
                let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                if if_indextoname(UInt32(message.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                    result[message.ifm_index] = message.ifm_data
                }
            }
            return result
        }
    }
}
