#if os(macOS) && arch(arm64)
import Foundation
import CoreML
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// The same independent native preprocessing executed in the Build 48 probe.
// Its Core Graphics resampling is not claimed pixel-identical to torchvision.
struct FormulaRaster {
    let width: Int
    let height: Int
    var rgb: [UInt8]

    func image() throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(rgb) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24,
                  bytesPerRow: width * 3, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw FormulaRecognitionEngineError("Could not create the native RGB image")
        }
        return image
    }

    func resized(width: Int, height: Int, quality: CGInterpolationQuality) throws -> FormulaRaster {
        guard width > 0, height > 0, width <= 32_768, height <= 32_768,
              width * height <= 32_000_000 else { throw FormulaRecognitionEngineError("Preprocessing intermediate exceeds the pixel budget") }
        return try Self.draw(image(), width: width, height: height, quality: quality)
    }

    static func draw(_ image: CGImage, width: Int, height: Int, quality: CGInterpolationQuality) throws -> FormulaRaster {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw FormulaRecognitionEngineError("Could not allocate the native RGBA bitmap")
        }
        // Alpha is composited over white before testing background polarity.
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.interpolationQuality = quality
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let pointer = context.data?.assumingMemoryBound(to: UInt8.self) else { throw FormulaRecognitionEngineError("Missing bitmap storage") }
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for index in 0..<(width * height) {
            for channel in 0..<3 { rgb[index * 3 + channel] = pointer[index * 4 + channel] }
        }
        return FormulaRaster(width: width, height: height, rgb: rgb)
    }

    func savePNG(to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw FormulaRecognitionEngineError("Could not create preprocessing PNG")
        }
        CGImageDestinationAddImage(destination, try image(), nil)
        guard CGImageDestinationFinalize(destination) else { throw FormulaRecognitionEngineError("Could not finish preprocessing PNG") }
    }
}

func prepareFormulaImage(_ data: Data, configuration: FormulaModelConfiguration.Picture,
                         preview: URL? = nil) throws -> (array: MLMultiArray, evidence: FormulaImagePreprocessing) {
    try Task.checkCancellation()
    guard data.count <= 64 * 1024 * 1024,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width > 0, image.height > 0, image.width <= 16_384, image.height <= 16_384,
          image.width * image.height <= 32_000_000 else { throw FormulaRecognitionEngineError("Image is invalid or exceeds the pixel/byte budget") }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    guard orientation == 1 else { throw FormulaRecognitionEngineError("Formula recognition currently requires an upright image (EXIF orientation 1); this image has orientation \(orientation). Rotate and save the image before recognition.") }
    var raster = try FormulaRaster.draw(image, width: image.width, height: image.height, quality: .none)
    func gray(_ offset: Int) -> Int {
        Int(0.2989 * Float(raster.rgb[offset]) + 0.587 * Float(raster.rgb[offset + 1]) + 0.114 * Float(raster.rgb[offset + 2]))
    }
    var borderTotal = 0.0, borderCount = 0
    for y in 0..<raster.height {
        for x in 0..<raster.width where y == 0 || x == 0 || y == raster.height - 1 || x == raster.width - 1 {
            borderTotal += Double(gray((y * raster.width + x) * 3)); borderCount += 1
        }
    }
    let borderMean = borderTotal / Double(borderCount)
    let inverted = borderMean < Double(configuration.darkBorder)
    if inverted { for index in raster.rgb.indices { raster.rgb[index] = 255 - raster.rgb[index] } }
    let grays = (0..<(raster.width * raster.height)).map { gray($0 * 3) }
    let minimum = grays.min()!, maximum = grays.max()!
    var left = 0, top = 0, right = raster.width - 1, bottom = raster.height - 1
    if maximum != minimum {
        left = raster.width; top = raster.height; right = -1; bottom = -1
        for y in 0..<raster.height {
            for x in 0..<raster.width {
                let intensity = Float(grays[y * raster.width + x] - minimum) * 255 / Float(maximum - minimum)
                if intensity < Float(configuration.cropGray) {
                    left = min(left, x); top = min(top, y); right = max(right, x); bottom = max(bottom, y)
                }
            }
        }
    }
    guard right >= left, bottom >= top else { throw FormulaRecognitionEngineError("No foreground survived the documented crop threshold") }
    let cropWidth = right - left + 1, cropHeight = bottom - top + 1
    var cropped = [UInt8](repeating: 0, count: cropWidth * cropHeight * 3)
    for y in 0..<cropHeight {
        for x in 0..<cropWidth {
            for c in 0..<3 { cropped[(y * cropWidth + x) * 3 + c] = raster.rgb[((top + y) * raster.width + left + x) * 3 + c] }
        }
    }
    raster = FormulaRaster(width: cropWidth, height: cropHeight, rgb: cropped)
    let size = configuration.size
    let firstWidth = cropWidth <= cropHeight ? size : size * cropWidth / cropHeight
    let firstHeight = cropHeight <= cropWidth ? size : size * cropHeight / cropWidth
    // Core Graphics interpolation is the chosen native alternative;
    // medium/high is NOT claimed to be torchvision bilinear/bicubic parity.
    raster = try raster.resized(width: firstWidth, height: firstHeight, quality: .medium)
    let finalWidth = firstWidth >= firstHeight ? size : max(1, firstWidth * size / firstHeight)
    let finalHeight = firstHeight >= firstWidth ? size : max(1, firstHeight * size / firstWidth)
    if finalWidth != firstWidth || finalHeight != firstHeight {
        raster = try raster.resized(width: finalWidth, height: finalHeight, quality: .high)
    }
    let offsetX = (size - finalWidth) / 2, offsetY = (size - finalHeight) / 2
    var padded = [UInt8](repeating: UInt8(configuration.padding), count: size * size * 3)
    for y in 0..<finalHeight {
        for x in 0..<finalWidth {
            for c in 0..<3 { padded[((offsetY + y) * size + offsetX + x) * 3 + c] = raster.rgb[(y * finalWidth + x) * 3 + c] }
        }
    }
    try Task.checkCancellation()
    if let preview { try FormulaRaster(width: size, height: size, rgb: padded).savePNG(to: preview) }
    let array = try MLMultiArray(shape: [1, 3, NSNumber(value: size), NSNumber(value: size)], dataType: .float16)
    array.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, strides in
        buffer.initialize(repeating: 0)
        for c in 0..<3 {
            for y in 0..<size {
                for x in 0..<size {
                    let normalized = (Float(padded[(y * size + x) * 3 + c]) / 255 - Float(configuration.mean[c])) / Float(configuration.std[c])
                    buffer[c * strides[1] + y * strides[2] + x * strides[3]] = Float16(normalized)
                }
            }
        }
    }
    let tensorHash = array.withUnsafeBytes { formulaDigest(Data($0)) }
    return (array, FormulaImagePreprocessing(sourceWidth: image.width, sourceHeight: image.height,
        orientation: orientation, alphaComposite: "white", inverted: inverted, borderMeanGray: borderMean,
        cropRectangle: [left, top, cropWidth, cropHeight], resizeStage1: [firstWidth, firstHeight],
        resizeStage2: [finalWidth, finalHeight], paddingLeftTop: [offsetX, offsetY],
        rawPixelPadding: configuration.padding, interpolation: ["CoreGraphics.medium", "CoreGraphics.high"],
        torchvisionPixelParityVerified: false, preparedRGBSHA256: formulaDigest(Data(padded)),
        tensorStorageSHA256: tensorHash))
}
#endif
