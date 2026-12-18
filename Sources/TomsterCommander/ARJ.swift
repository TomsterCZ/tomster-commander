import Foundation
import zlib

/// Reader for ARJ archives, which the system archive library does not know.
/// Handles stored files and the four ARJ compression methods; no passwords, no split volumes.
final class ARJReader: ArchiveReader {
    private let name: String
    private let data: Data
    private var pos = 0
    private var decoder: ARJDecoder?
    private var expectedCRC: UInt32 = 0
    private var crc: UInt32 = 0
    private var currentName = ""

    init(_ url: URL) throws {
        name = url.lastPathComponent
        data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard try header() != nil else { throw damaged() }          // the main header describes the archive itself
    }

    func close() {}

    private func damaged(_ why: String = "not an ARJ archive, or damaged") -> Archive.Failure {
        Archive.Failure(message: "Cannot read \(name): \(why)")
    }

    private func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, pos + n <= data.count else { throw damaged("the file is cut short") }
        defer { pos += n }
        return [UInt8](data[(data.startIndex + pos)..<(data.startIndex + pos + n)])
    }

    private static func le(_ b: [UInt8], _ at: Int, _ n: Int) -> Int {
        (0..<n).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) }
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt32 {
        UInt32(bytes.withUnsafeBufferPointer { crc32(0, $0.baseAddress, uInt($0.count)) })
    }

    /// The next header block, or nil at the end-of-archive mark.
    private func header() throws -> [UInt8]? {
        guard try take(2) == [0x60, 0xEA] else { throw damaged() }
        let size = ARJReader.le(try take(2), 0, 2)
        if size == 0 { return nil }
        guard size >= 30, size <= 2600 else { throw damaged() }
        let body = try take(size)
        guard ARJReader.checksum(body) == UInt32(ARJReader.le(try take(4), 0, 4)) else { throw damaged("a header is corrupted") }
        while true {                                                 // extended headers: skipped
            let extra = ARJReader.le(try take(2), 0, 2)
            if extra == 0 { break }
            _ = try take(extra + 4)
        }
        return body
    }

    func next() throws -> ArchiveItem? {
        decoder = nil
        while true {
            guard let h = try header() else { return nil }
            let first = Int(h[0]), host = h[3], flags = h[4], method = h[5], kind = h[6]
            let packed = ARJReader.le(h, 12, 4), original = ARJReader.le(h, 16, 4)
            guard first >= 30, first < h.count, packed <= data.count - pos else { throw damaged("the file is cut short") }
            let start = pos
            pos += packed
            if kind == 2 || kind == 4 { continue }                   // comments and volume labels
            if flags & 0x0C != 0 { throw damaged("archives split into several volumes are not supported") }

            let raw = Array(h[first...].prefix { $0 != 0 })
            // DOS-era names use the Central European code page when they are not valid UTF-8.
            let cp852 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosLatin2.rawValue)))
            var path = String(bytes: raw, encoding: .utf8) ?? String(bytes: raw, encoding: cp852) ?? ""
            if host != 2 && host != 8 { path = path.replacingOccurrences(of: "\\", with: "/") }   // not Unix / NeXT

            let isDir = kind == 3
            let encrypted = flags & 0x01 != 0
            if !isDir {
                guard method <= 4 else { throw damaged("unknown compression method \(method)") }
                decoder = ARJDecoder(data: data, from: data.startIndex + start, count: packed, size: original, method: Int(method))
                expectedCRC = UInt32(ARJReader.le(h, 20, 4))
                crc = 0
                currentName = path
            }
            let mode = (host == 2 || host == 8) ? mode_t(ARJReader.le(h, 26, 2) & 0o777) : 0o644
            return ArchiveItem(path: path, type: isDir ? S_IFDIR : S_IFREG, size: Int64(original),
                               modified: ARJReader.dosDate(ARJReader.le(h, 8, 4)), permissions: mode == 0 ? 0o644 : mode,
                               encrypted: encrypted)
        }
    }

    /// The next piece of the current file, empty at its end. The checksum is verified before the end is reported.
    func read() throws -> Data {
        guard let decoder else { return Data() }
        guard let chunk = decoder.next() else { throw damaged("“\(currentName)” is corrupted") }
        if chunk.isEmpty {
            if crc != expectedCRC { throw damaged("“\(currentName)” is corrupted (checksum does not match)") }
        } else {
            crc = chunk.withUnsafeBufferPointer { UInt32(crc32(uLong(crc), $0.baseAddress, uInt($0.count))) }
        }
        return Data(chunk)
    }

    private static func dosDate(_ d: Int) -> Date? {
        var c = DateComponents()
        c.year = (d >> 25) + 1980; c.month = (d >> 21) & 15; c.day = (d >> 16) & 31
        c.hour = (d >> 11) & 31; c.minute = (d >> 5) & 63; c.second = (d & 31) * 2
        return d == 0 ? nil : Calendar(identifier: .gregorian).date(from: c)
    }
}

/// Unpacks one ARJ entry. Methods 1–3 are LZ77 with Huffman codes, method 4 is a simpler LZ77.
private final class ARJDecoder {
    private let data: Data
    private var at: Int
    private let end: Int
    private let method: Int
    private var remaining: Int
    private var bits: UInt32 = 0, bitCount = 0
    private var overrun = 0
    private var bad = false

    private static let windowSize = 1 << 15
    private var window = [UInt8](repeating: 0, count: windowSize)
    private var w = 0
    private var copyLength = 0, copyFrom = 0

    private var blockLeft = 0
    private var literals = Huffman([]), distances = Huffman([])

    init(data: Data, from: Int, count: Int, size: Int, method: Int) {
        self.data = data; at = from; end = from + count; remaining = size; self.method = method
    }

    /// Up to 1 MB of output, empty when done, nil when the packed data makes no sense.
    func next() -> [UInt8]? {
        let want = min(remaining, 1 << 20)
        var out: [UInt8] = []
        out.reserveCapacity(want)
        if method == 0 {
            guard at + want <= end else { return nil }
            out = [UInt8](data[at..<(at + want)])
            at += want
        } else {
            let mask = ARJDecoder.windowSize - 1
            while out.count < want {
                if copyLength > 0 {
                    let b = window[copyFrom & mask]
                    copyFrom += 1; copyLength -= 1
                    window[w] = b; w = (w + 1) & mask
                    out.append(b)
                    continue
                }
                var length = 0, distance = 0, literal: UInt8 = 0
                if method == 4 {
                    let n = run(from: 0, to: 7)
                    if n == 0 { literal = UInt8(get(8)) } else { length = n + 2; distance = run(from: 9, to: 13) }
                } else {
                    if blockLeft == 0 && !readTables() { return nil }
                    blockLeft -= 1
                    let c = decode(literals)
                    if c < 256 { literal = UInt8(c & 255) } else {
                        length = c - 253
                        let j = decode(distances)
                        distance = j == 0 ? 0 : (1 << (j - 1)) + get(j - 1)
                    }
                }
                if bad || overrun > 4 { return nil }
                if length == 0 {
                    window[w] = literal; w = (w + 1) & mask
                    out.append(literal)
                } else {
                    copyLength = length
                    copyFrom = w - distance - 1 + ARJDecoder.windowSize
                }
            }
        }
        remaining -= out.count
        return out
    }

    // MARK: Bits

    private func get(_ n: Int) -> Int {
        if n == 0 { return 0 }
        while bitCount < n {
            var byte: UInt32 = 0
            if at < end { byte = UInt32(data[at]); at += 1 } else { overrun += 1 }
            bits = (bits << 8) | byte
            bitCount += 8
        }
        bitCount -= n
        return Int((bits >> UInt32(bitCount)) & ((1 << UInt32(n)) - 1))
    }

    /// Method 4 numbers: a run of 1-bits picks the range, then that many bits give the value in it.
    private func run(from: Int, to: Int) -> Int {
        var base = 0, step = 1 << from, width = from
        while width < to {
            if get(1) == 0 { break }
            base += step; step <<= 1; width += 1
        }
        return base + get(width)
    }

    // MARK: Huffman tables of methods 1–3

    /// Canonical Huffman code, given as the code length of every symbol.
    private struct Huffman {
        var single: Int?
        var count = [Int](repeating: 0, count: 17)
        var symbols: [Int] = []

        init(single: Int) { self.single = single }
        init(_ lengths: [Int]) {
            for l in lengths where l > 0 { count[l] += 1 }
            for l in 1...16 { for (s, n) in lengths.enumerated() where n == l { symbols.append(s) } }
        }
    }

    private func decode(_ h: Huffman) -> Int {
        if let s = h.single { return s }
        var code = 0, first = 0, index = 0
        for length in 1...16 {
            code |= get(1)
            let n = h.count[length]
            if code - first < n { return h.symbols[index + code - first] }
            index += n
            first = (first + n) << 1
            code <<= 1
        }
        bad = true
        return 0
    }

    private func readTables() -> Bool {
        blockLeft = get(16)
        if blockLeft == 0 { return false }
        guard let lengthCodes = readShort(size: 19, bits: 5, gapAt: 3), readLiterals(lengthCodes),
              let d = readShort(size: 17, bits: 5, gapAt: -1) else { return false }
        distances = d
        return !bad
    }

    private func readShort(size: Int, bits: Int, gapAt: Int) -> Huffman? {
        let n = get(bits)
        if n == 0 {
            let s = get(bits)
            return s < size ? Huffman(single: s) : nil
        }
        guard n <= size else { return nil }
        var lengths = [Int](repeating: 0, count: size)
        var i = 0
        while i < n {
            var l = get(3)
            if l == 7 { while get(1) == 1 { l += 1; if l > 16 { return nil } } }
            lengths[i] = l
            i += 1
            if i == gapAt { i += get(2) }
        }
        return Huffman(lengths)
    }

    private func readLiterals(_ lengthCodes: Huffman) -> Bool {
        let size = 510
        let n = get(9)
        if n == 0 {
            let s = get(9)
            literals = Huffman(single: s)
            return s < size
        }
        guard n <= size else { return false }
        var lengths = [Int](repeating: 0, count: size)
        var i = 0
        while i < n {
            let c = decode(lengthCodes)
            if bad { return false }
            if c <= 2 {                                   // a run of unused symbols
                i += c == 0 ? 1 : c == 1 ? get(4) + 3 : get(9) + 20
            } else {
                lengths[i] = c - 2
                i += 1
            }
        }
        literals = Huffman(lengths)
        return i <= size
    }
}
