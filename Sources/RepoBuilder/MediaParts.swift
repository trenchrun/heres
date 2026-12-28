import Foundation

/// Writes a rich text file.
enum Rtf {
    /// A bold title and its paragraphs in Helvetica, each on a line of its own; ASCII text only.
    static func document(title: String, _ paragraphs: [String]) -> Data {
        let body = paragraphs.map { "{\\pard\\sa120\\f0\\fs24 \(escaped($0))\\par}\n" }.joined()
        return Data("{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0\\fswiss Helvetica;}}\n{\\pard\\sa240\\f0\\b\\fs40 \(escaped(title))\\par}\n\(body)}\n".utf8)
    }

    private static func escaped(_ text: String) -> String {
        precondition(text.allSatisfy(\.isASCII), "\(text) has characters outside ASCII")
        return text.map { "\\{}".contains($0) ? "\\\($0)" : String($0) }.joined()
    }
}

/// Writes a flat RGB Photoshop file.
enum Psd {
    static let width = 480, height = 320

    /// One circle in the middle of a plain background, uncompressed, colors as 0xRRGGBB, with a caption in its IPTC metadata when given.
    static func circle(radius: Int, color: UInt32, background: UInt32, caption: String? = nil) -> Data {
        let resources = caption.map(captionResource) ?? Data()
        var file = Data("8BPS".utf8)
        file.append(big: UInt16(1))
        file.append(Data(count: 6))
        file.append(big: UInt16(3))
        file.append(big: UInt32(height))
        file.append(big: UInt32(width))
        // bits per channel, then RGB color mode
        file.append(big: UInt16(8))
        file.append(big: UInt16(3))
        // no color mode data
        file.append(big: UInt32(0))
        file.append(big: UInt32(resources.count))
        file.append(resources)
        // no layers, then uncompressed pixels, one channel after the other
        file.append(big: UInt32(0))
        file.append(big: UInt16(0))
        for shift in [16, 8, 0] {
            let (inside, outside) = (UInt8(color >> shift & 0xFF), UInt8(background >> shift & 0xFF))
            for y in 0..<height {
                let dy = y - height / 2
                file.append(contentsOf: (0..<width).map { x in
                    let dx = x - width / 2
                    return dx * dx + dy * dy <= radius * radius ? inside : outside
                })
            }
        }
        return file
    }

    // the IPTC-NAA image resource, 0x0404, holding the caption dataset, 2:120
    private static func captionResource(_ caption: String) -> Data {
        var dataset = Data([0x1C, 2, 120])
        dataset.append(big: UInt16(caption.utf8.count))
        dataset.append(Data(caption.utf8))
        var resource = Data("8BIM".utf8)
        resource.append(big: UInt16(0x0404))
        // an empty name, padded to two bytes
        resource.append(big: UInt16(0))
        resource.append(big: UInt32(dataset.count))
        resource.append(dataset)
        if !dataset.count.isMultiple(of: 2) { resource.append(0) }
        return resource
    }
}

/// Writes a WAV file.
enum Wav {
    /// Mono 8-bit silence at 8 kHz.
    static func silence(seconds: Int) -> Data {
        let rate = 8_000
        // 0x80 is the middle of unsigned 8-bit samples
        let samples = Data(repeating: 0x80, count: rate * seconds)
        var file = Data("RIFF".utf8)
        file.append(little: UInt32(36 + samples.count))
        file.append(Data("WAVEfmt ".utf8))
        file.append(little: UInt32(16))
        // PCM, one channel
        file.append(little: UInt16(1))
        file.append(little: UInt16(1))
        // samples and bytes a second, then bytes and bits a sample
        file.append(little: UInt32(rate))
        file.append(little: UInt32(rate))
        file.append(little: UInt16(1))
        file.append(little: UInt16(8))
        file.append(Data("data".utf8))
        file.append(little: UInt32(samples.count))
        file.append(samples)
        return file
    }
}

/// Writes a binary STL model.
enum Stl {
    typealias Triangle = (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)

    /// A solid of triangles, each with its corners counterclockwise seen from outside.
    static func solid(_ triangles: [Triangle]) -> Data {
        var file = Data(count: 80)
        file.append(little: UInt32(triangles.count))
        for (a, b, c) in triangles {
            for vector in [normal(a, b, c), a, b, c] {
                for axis in 0..<3 { file.append(little: vector[axis].bitPattern) }
            }
            // no attributes
            file.append(little: UInt16(0))
        }
        return file
    }

    private static func normal(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> SIMD3<Float> {
        let (u, v) = (b - a, c - a)
        let cross = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
        return cross / (cross * cross).sum().squareRoot()
    }
}

private extension Data {
    mutating func append<Value: FixedWidthInteger>(big value: Value) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
