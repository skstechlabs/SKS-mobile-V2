// Reads the text out of a screenshot with the system Vision OCR so screens can be
// identified, and text positions located for pixel sampling, without viewing images.
//
// Build: swiftc -O -o ocr ocr.swift
// Usage: ./ocr IMAGE [minY maxY]      -> "x,y w,h  text" per line, in image pixels
import Foundation
import Vision
import AppKit

let args = CommandLine.arguments
guard args.count > 1, let image = NSImage(contentsOfFile: args[1]),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write("usage: ocr IMAGE [minY maxY]\n".data(using: .utf8)!)
    exit(2)
}
let minY = args.count > 2 ? Int(args[2])! : 0
let maxY = args.count > 3 ? Int(args[3])! : cg.height

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])

for obs in (request.results ?? []) {
    guard let top = obs.topCandidates(1).first else { continue }
    let b = obs.boundingBox  // normalised, origin bottom-left
    let x = Int(b.minX * CGFloat(cg.width))
    let y = Int((1 - b.maxY) * CGFloat(cg.height))
    let w = Int(b.width * CGFloat(cg.width))
    let h = Int(b.height * CGFloat(cg.height))
    if y + h < minY || y > maxY { continue }
    print("\(x),\(y) \(w),\(h)  \(top.string)")
}
