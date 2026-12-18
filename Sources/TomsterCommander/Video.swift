import AVFoundation
import ImageIO
import WebKit

/// Writes pictures one after another into an MP4 (H.264) film.
final class VideoWriter {
    let url: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width, height: Int
    private let fps: Int32
    private var count: Int64 = 0

    init(_ url: URL, width: Int, height: Int, fps: Int32) throws {
        self.url = url; self.width = width; self.height = height; self.fps = fps
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000]])
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ image: CGImage) -> Bool {
        var waited = 0
        while !input.isReadyForMoreMediaData && waited < 500 { Thread.sleep(forTimeInterval: 0.01); waited += 1 }
        guard input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return false }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { return false }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: count, timescale: fps)) else { return false }
        count += 1
        return true
    }

    func finish() async -> Bool {
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Receives the frames the map page draws; answering "no" stops it.
final class VideoFrames: NSObject, WKScriptMessageHandlerWithReply {
    private weak var model: TravelModel?
    init(_ model: TravelModel) { self.model = model }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
            guard let model, let video = model.video, let body = message.body as? [String: Any],
                  let text = body["frame"] as? String, let comma = text.firstIndex(of: ","),
                  let data = Data(base64Encoded: String(text[text.index(after: comma)...])),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil), video.add(image),
                  let index = body["index"] as? Int, let total = body["total"] as? Int else { replyHandler(false, nil); return }
            model.progress = Double(index + 1) / Double(total)
            replyHandler(true, nil)
        }
    }
}
