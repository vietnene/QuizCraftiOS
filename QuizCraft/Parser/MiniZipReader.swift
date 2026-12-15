import Foundation
import Compression

/// Lightweight pure-Swift ZIP archive reader supporting Stored (0) and Deflate (8) entries,
/// including archives created with Data Descriptors (common in .docx files from Word / Google Docs).
final class MiniZipReader {
    struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
    }

    private let data: Data
    private(set) var entries: [String: Entry] = [:]

    init(data: Data) throws {
        self.data = data
        try parseCentralDirectory()
    }

    func extractData(for path: String) -> Data? {
        let normalized = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let entry = entries[normalized] ?? entries.first(where: { $0.key.lowercased() == normalized.lowercased() })?.value else {
            return nil
        }
        return decompress(entry: entry)
    }

    private func parseCentralDirectory() throws {
        let totalLen = data.count
        guard totalLen >= 22 else {
            throw DocumentExtractionError.invalidArchive
        }

        // Locate End of Central Directory signature: 0x06054b50
        let maxCommentSearch = min(totalLen - 22, 65535)
        var eocdOffset: Int? = nil
        for i in 0...maxCommentSearch {
            let pos = totalLen - 22 - i
            if readUInt32(at: pos) == 0x06054b50 {
                eocdOffset = pos
                break
            }
        }
        guard let eocd = eocdOffset else {
            throw DocumentExtractionError.invalidArchive
        }

        let entryCount = Int(readUInt16(at: eocd + 10))
        let cdOffset = Int(readUInt32(at: eocd + 16))
        guard cdOffset >= 0 && cdOffset < totalLen else {
            throw DocumentExtractionError.invalidArchive
        }

        var cursor = cdOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= totalLen, readUInt32(at: cursor) == 0x02014b50 else {
                break
            }
            let method = readUInt16(at: cursor + 10)
            let compSize = readUInt32(at: cursor + 20)
            let uncompSize = readUInt32(at: cursor + 24)
            let nameLen = Int(readUInt16(at: cursor + 28))
            let extraLen = Int(readUInt16(at: cursor + 30))
            let commentLen = Int(readUInt16(at: cursor + 32))
            let localOffset = readUInt32(at: cursor + 42)

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= totalLen else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""

            entries[name] = Entry(
                name: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            )

            cursor = nameEnd + extraLen + commentLen
        }
    }

    private func decompress(entry: Entry) -> Data? {
        let lhOffset = Int(entry.localHeaderOffset)
        guard lhOffset + 30 <= data.count, readUInt32(at: lhOffset) == 0x04034b50 else {
            return nil
        }
        let localNameLen = Int(readUInt16(at: lhOffset + 26))
        let localExtraLen = Int(readUInt16(at: lhOffset + 28))
        let dataStart = lhOffset + 30 + localNameLen + localExtraLen
        let dataEnd = dataStart + Int(entry.compressedSize)
        guard dataStart >= 0, dataEnd <= data.count else {
            return nil
        }

        let compressedSlice = data.subdata(in: dataStart..<dataEnd)

        if entry.compressionMethod == 0 {
            return compressedSlice
        } else if entry.compressionMethod == 8 {
            return inflateRawDeflate(compressedSlice, expectedSize: Int(entry.uncompressedSize))
        }
        return nil
    }

    private func inflateRawDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
        guard !compressed.isEmpty else { return Data() }

        let dummyPointer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPointer.deallocate() }

        var stream = compression_stream(
            dst_ptr: dummyPointer,
            dst_size: 0,
            src_ptr: UnsafePointer(dummyPointer),
            src_size: 0,
            state: nil
        )

        var status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard status != COMPRESSION_STATUS_ERROR else { return nil }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = max(65536, min(expectedSize + 1024, 512 * 1024))
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        if expectedSize > 0 && expectedSize < 50_000_000 {
            output.reserveCapacity(expectedSize)
        }

        let success: Bool = compressed.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.src_ptr = base
            stream.src_size = compressed.count

            while true {
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))

                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }

                if status == COMPRESSION_STATUS_END {
                    return true
                } else if status == COMPRESSION_STATUS_ERROR {
                    return false
                } else if stream.src_size == 0 && produced == 0 {
                    return !output.isEmpty
                }
            }
        }

        return success ? output : nil
    }

    private func readUInt16(at offset: Int) -> UInt16 {
        let b0 = UInt16(data[offset])
        let b1 = UInt16(data[offset + 1])
        return b0 | (b1 << 8)
    }

    private func readUInt32(at offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset])
        let b1 = UInt32(data[offset + 1])
        let b2 = UInt32(data[offset + 2])
        let b3 = UInt32(data[offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
