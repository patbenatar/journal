// Extracts frames from a simulator recording for review:
//   swift extract_frames.swift <video.mp4> <out dir> [fps]
import AVFoundation
import AppKit

let args = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let out = URL(fileURLWithPath: args[2])
let fps = args.count > 3 ? Double(args[3])! : 8
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: 600, height: 1300)

let semaphore = DispatchSemaphore(value: 0)
Task {
    let duration = try await asset.load(.duration).seconds
    var t = 0.0, i = 0
    while t < duration {
        if let (image, _) = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
            let rep = NSBitmapImageRep(cgImage: image)
            let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.6])!
            try data.write(to: out.appendingPathComponent(String(format: "f%04d_%06.2fs.jpg", i, t)))
        }
        t += 1 / fps; i += 1
    }
    print("extracted \(i) frames over \(duration)s")
    semaphore.signal()
}
semaphore.wait()
