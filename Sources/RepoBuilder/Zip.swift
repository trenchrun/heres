import Foundation

/// Writes a zip archive of `entries` in order: each deflated with Foundation's zlib (raw DEFLATE) unless `stored`, with a fixed modification time.
public enum Zip {
    // 1980-01-01 00:00 in MS-DOS date and time fields, the earliest they hold
    private static let dosDate: UInt16 = 0x0021, dosTime: UInt16 = 0
    private static let utf8Flag: UInt16 = 0x0800, version: UInt16 = 20

    /// The archive's bytes: local headers and data, then the central directory, without Zip64 or extra fields.
    public static func archive(_ entries: [(name: String, data: Data)], stored: Bool = false) throws -> Data {
        var archive = Data(), directory = Data()
        for entry in entries {
            let name = Data(entry.name.utf8)
            let body = stored ? entry.data : try (entry.data as NSData).compressed(using: .zlib) as Data
            guard name.count <= UInt16.max, archive.count <= UInt32.max, body.count <= UInt32.max, entry.data.count <= UInt32.max else {
                throw RepoBuilderError(arguments: ["zip", entry.name], exitCode: 1, output: "the entry or the archive needs Zip64, which Zip doesn't write")
            }
            let method: UInt16 = stored ? 0 : 8
            var fields = Data()
            fields.append(little: utf8Flag)
            fields.append(little: method)
            fields.append(little: dosTime)
            fields.append(little: dosDate)
            fields.append(little: crc32(entry.data))
            fields.append(little: UInt32(body.count))
            fields.append(little: UInt32(entry.data.count))
            fields.append(little: UInt16(name.count))
            // no extra field
            fields.append(little: UInt16(0))

            directory.append(little: UInt32(0x0201_4b50))
            directory.append(little: version)
            directory.append(little: version)
            directory.append(fields)
            // comment length, disk number, internal and external attributes
            directory.append(little: UInt16(0))
            directory.append(little: UInt16(0))
            directory.append(little: UInt16(0))
            directory.append(little: UInt32(0))
            directory.append(little: UInt32(archive.count))
            directory.append(name)

            archive.append(little: UInt32(0x0403_4b50))
            archive.append(little: version)
            archive.append(fields)
            archive.append(name)
            archive.append(body)
        }
        guard entries.count <= UInt16.max, archive.count + directory.count <= UInt32.max else {
            throw RepoBuilderError(arguments: ["zip"], exitCode: 1, output: "the archive needs Zip64, which Zip doesn't write")
        }
        let directoryOffset = UInt32(archive.count)
        archive.append(directory)
        archive.append(little: UInt32(0x0605_4b50))
        // this disk and the directory's disk
        archive.append(little: UInt16(0))
        archive.append(little: UInt16(0))
        archive.append(little: UInt16(entries.count))
        archive.append(little: UInt16(entries.count))
        archive.append(little: UInt32(directory.count))
        archive.append(little: directoryOffset)
        // comment length
        archive.append(little: UInt16(0))
        return archive
    }

    private static let crcTable: [UInt32] = (0..<256).map { byte in
        (0..<8).reduce(UInt32(byte)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
    }

    private static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { crc, byte in crcTable[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8) }
    }
}

private extension Data {
    mutating func append<Value: FixedWidthInteger>(little value: Value) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
