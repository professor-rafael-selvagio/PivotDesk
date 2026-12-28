#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

INPUT_PNG="Assets/Icons/icon_v3_studio_dark.png"
OUTPUT_ICNS="Assets/AppIcon.icns"
WORK_DIR="/tmp/pivotdesk-iconset"
ICONSET_DIR="${WORK_DIR}/AppIcon.iconset"
MASTER_PNG="/tmp/pivotdesk-icon-1024.png"

if [[ ! -f "${INPUT_PNG}" ]]; then
    echo "Error: Input icon not found at ${INPUT_PNG}" >&2
    exit 1
fi

rm -rf "${WORK_DIR}"
mkdir -p "${ICONSET_DIR}"
mkdir -p "$(dirname "${OUTPUT_ICNS}")"

swift -module-cache-path /tmp/swift-module-cache -e '
import AppKit
import CoreGraphics
import Foundation

let inputPath = "'"${INPUT_PNG}"'"
let outputPath = "'"${MASTER_PNG}"'"

guard let nsImage = NSImage(contentsOfFile: inputPath) else {
    fputs("Failed to load image at \(inputPath)\n", stderr)
    exit(1)
}

let canvasSize = 1024
guard let srcRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: canvasSize * 4,
    bitsPerPixel: 32
) else {
    fputs("Failed to create source bitmap rep\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: srcRep)
nsImage.draw(
    in: NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize),
    from: .zero,
    operation: .copy,
    fraction: 1.0
)
NSGraphicsContext.restoreGraphicsState()

guard let data = srcRep.bitmapData else {
    fputs("Missing bitmapData\n", stderr)
    exit(1)
}

let bytesPerRow = srcRep.bytesPerRow
let spp = srcRep.samplesPerPixel
var minX = canvasSize
var minY = canvasSize
var maxX = -1
var maxY = -1

for y in 0..<canvasSize {
    let row = data + y * bytesPerRow
    for x in 0..<canvasSize {
        let px = row + x * spp
        let r = px[0]
        let g = px[1]
        let b = px[2]
        if r < 235 || g < 235 || b < 235 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}

let cropRect: CGRect
if maxX >= minX && maxY >= minY {
    let bboxW = maxX - minX + 1
    let bboxH = maxY - minY + 1
    let side = max(bboxW, bboxH)
    let centerX = Double(minX) + Double(bboxW) / 2.0
    let centerY = Double(minY) + Double(bboxH) / 2.0
    let x0 = max(0, min(canvasSize - side, Int((centerX - Double(side) / 2.0).rounded())))
    let y0 = max(0, min(canvasSize - side, Int((centerY - Double(side) / 2.0).rounded())))
    cropRect = CGRect(x: x0, y: y0, width: side, height: side)
} else {
    cropRect = CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
}

guard let srcCG = srcRep.cgImage,
      let croppedCG = srcCG.cropping(to: cropRect) else {
    fputs("Failed to crop CGImage\n", stderr)
    exit(1)
}

guard let dstRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: canvasSize * 4,
    bitsPerPixel: 32
) else {
    fputs("Failed to create destination bitmap rep\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: dstRep)
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()

let insetRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let clipPath = NSBezierPath(roundedRect: insetRect, xRadius: 185, yRadius: 185)
clipPath.addClip()

let croppedImage = NSImage(cgImage: croppedCG, size: insetRect.size)
croppedImage.draw(
    in: insetRect,
    from: .zero,
    operation: .sourceOver,
    fraction: 1.0
)
NSGraphicsContext.restoreGraphicsState()

guard let pngData = dstRep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

try pngData.write(to: URL(fileURLWithPath: outputPath))
'

sips -z 16 16     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
sips -z 1024 1024 "${MASTER_PNG}" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null

iconutil -c icns "${ICONSET_DIR}" -o "${OUTPUT_ICNS}"
echo "Generated ${OUTPUT_ICNS}"
