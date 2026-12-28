import Foundation
import CryptoKit
import zlib

enum TelemetryEncoder {
    static func jsonData<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func gzip(_ input: Data) throws -> Data {
        guard !input.isEmpty else { return Data() }
        var stream = z_stream()
        let status = deflateInit2_(
            &stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED,
            MAX_WBITS + 16, MAX_MEM_LEVEL, Z_DEFAULT_STRATEGY,
            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)
        )
        guard status == Z_OK else {
            throw CrediSafeError.storage("GZIP initialization failed (\(status)).")
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        let result = input.withUnsafeBytes { rawBuffer -> Int32 in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return Z_STREAM_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(input.count)
            var finalStatus: Int32 = Z_OK
            repeat {
                var buffer = [UInt8](repeating: 0, count: 16_384)
                finalStatus = buffer.withUnsafeMutableBytes { outBuffer in
                    stream.next_out = outBuffer.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(outBuffer.count)
                    return deflate(&stream, Z_FINISH)
                }
                let written = buffer.count - Int(stream.avail_out)
                if written > 0 { output.append(contentsOf: buffer.prefix(written)) }
                if finalStatus != Z_OK && finalStatus != Z_STREAM_END && finalStatus != Z_BUF_ERROR {
                    return finalStatus
                }
            } while finalStatus != Z_STREAM_END
            return finalStatus
        }
        guard result == Z_STREAM_END else {
            throw CrediSafeError.storage("GZIP compression failed (\(result)).")
        }
        return output
    }
}
