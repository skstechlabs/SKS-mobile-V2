// Extracts frames from a `simctl io recordVideo` capture and reports each
// frame's mean luminance, so a launch flash (a bright frame before the dark
// first frame) can be found without viewing the video. ffmpeg is not installed
// on this machine; AVFoundation is.
//
// Build: swiftc -O -o frames frames.swift
// Usage: ./frames VIDEO.mov [step-seconds] [out-prefix]
//        prints "t=<seconds> mean_luma=<value>" per sampled frame and, when an
//        out-prefix is given, writes each sampled frame as <prefix><index>.png
import AVFoundation
import Foundation
import AppKit

let args = CommandLine.arguments
guard args.count > 1 else {
    FileHandle.standardError.write("usage: frames VIDEO.mov [step] [prefix]\n".data(using: .utf8)!)
    exit(2)
}
let step = args.count > 2 ? Double(args[2])! : 1.0 / 30.0
let prefix: String? = args.count > 3 ? args[3] : nil

let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero

let semaphore = DispatchSemaphore(value: 0)
var duration: Double = 0
Task {
    duration = try await CMTimeGetSeconds(asset.load(.duration))
    semaphore.signal()
}
semaphore.wait()

var index = 0
var t = 0.0
while t < duration {
    let time = CMTime(seconds: t, preferredTimescale: 600)
    guard let cg = try? generator.copyCGImage(at: time, actualTime: nil) else {
        t += step; index += 1; continue
    }
    // Mean luminance over a coarse grid - enough to tell a light frame from a
    // dark one without decoding every pixel.
    let width = cg.width, height = cg.height
    let bytesPerRow = width * 4
    var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
    let ctx = CGContext(data: &buffer, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    var sum = 0.0, n = 0
    for y in stride(from: 0, to: height, by: 8) {
        for x in stride(from: 0, to: width, by: 8) {
            let o = y * bytesPerRow + x * 4
            sum += 0.2126 * Double(buffer[o]) + 0.7152 * Double(buffer[o + 1])
                 + 0.0722 * Double(buffer[o + 2])
            n += 1
        }
    }
    print(String(format: "t=%.3f mean_luma=%.2f", t, sum / Double(n)))
    if let prefix = prefix {
        let rep = NSBitmapImageRep(cgImage: cg)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: String(format: "%@%03d.png", prefix, index)))
        }
    }
    t += step
    index += 1
}
