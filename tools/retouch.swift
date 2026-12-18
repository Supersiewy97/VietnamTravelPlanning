// Retouch our four couple photos: crop, then light and colour only (no reshaping).
// Re-runnable:  swift tools/retouch.swift <source-dir> <out-dir>
// Source files: IMG_5533.jpg IMG_6262.jpg IMG_6043.jpg IMG_6392.jpg (long side 1600).
// Writes full-resolution PNGs; tools/pack.py then sizes and compresses them to images/*.webp.
// Rules: no slimming, no eye/nose/teeth edits, no blemish removal, no generated fill.
// Face smoothing is capped at 10% and limited to Vision face boxes.
import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: swift retouch.swift <src> <out>"); exit(1) }
let src = URL(fileURLWithPath: args[1]), out = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let ctx = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

struct Job {
  let file: String, name: String
  let crop: CGRect                    // top-left origin, in oriented pixels
  var redact: [CGRect] = []           // top-left origin, pixelated before cropping
  var exposure: Float = 0
  var highlight: Float = 1            // CIHighlightShadowAdjust: <1 pulls highlights down
  var shadow: Float = 0               // >0 lifts shadows
  var warmth: Float = 0               // kelvin shift toward warm
  var vibrance: Float = 0
  var saturation: Float = 1
  var redDesat: Float = 0             // extra desaturation on strong red/orange
  var noise: Float = 0
  var smooth: Float = 0               // 0...0.10, faces only
}

let jobs: [Job] = [
  Job(file: "IMG_5533", name: "us-kiss", crop: CGRect(x: 0, y: 110, width: 1100, height: 1375),
      highlight: 0.8, shadow: 0.25, warmth: 1000, vibrance: 0.12),
  Job(file: "IMG_6262", name: "us-plane", crop: CGRect(x: 190, y: 350, width: 1000, height: 1250),
      highlight: 0.6, shadow: 0.3, warmth: 350, noise: 0.02, smooth: 0.10),
  Job(file: "IMG_6043", name: "us-run", crop: CGRect(x: 450, y: 620, width: 700, height: 875),
      redact: [CGRect(x: 660, y: 980, width: 130, height: 100), CGRect(x: 876, y: 1100, width: 144, height: 110)],
      exposure: -0.15, warmth: 700, saturation: 0.8),
  Job(file: "IMG_6392", name: "us-cheryl", crop: CGRect(x: 60, y: 530, width: 890, height: 890),
      warmth: 650, redDesat: 0.2, smooth: 0.10),
]

// Shared grade as a colour cube: optional red/orange desaturation, then shadows lean wine-brown.
func gradeCube(redDesat: Float) -> CIFilter {
  let n = 32
  var data = [Float](repeating: 0, count: n * n * n * 4)
  var i = 0
  for b in 0..<n { for g in 0..<n { for r in 0..<n {
    var R = Float(r) / Float(n - 1), G = Float(g) / Float(n - 1), B = Float(b) / Float(n - 1)
    let lum = 0.2126 * R + 0.7152 * G + 0.0722 * B
    if redDesat > 0 {
      let m = min(max((R - max(G, B)) * 3, 0), 1) * redDesat
      R = R + (lum - R) * m; G = G + (lum - G) * m; B = B + (lum - B) * m
    }
    let sh = pow(max(0, 1 - lum / 0.45), 2) * 0.16
    R = R * (1 - sh) + 0.30 * sh; G = G * (1 - sh) + 0.14 * sh; B = B * (1 - sh) + 0.13 * sh
    data[i] = R; data[i + 1] = G; data[i + 2] = B; data[i + 3] = 1; i += 4
  }}}
  let f = CIFilter.colorCubeWithColorSpace()
  f.cubeDimension = Float(n)
  f.cubeData = data.withUnsafeBufferPointer { Data(buffer: $0) }
  f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
  return f
}

for job in jobs {
  let url = src.appendingPathComponent(job.file + ".jpg")
  guard var img = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { print("missing \(url.path)"); continue }
  img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
  let H = img.extent.height
  func ci(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height) }

  // 1. Redact race bibs: coarse pixelate plus blur, so no digit survives.
  for r in job.redact {
    let box = ci(r)
    let pix = CIFilter.pixellate(); pix.inputImage = img.clampedToExtent(); pix.scale = 16; pix.center = CGPoint(x: box.midX, y: box.midY)
    let soft = pix.outputImage!.applyingGaussianBlur(sigma: 4).cropped(to: box)
    img = soft.composited(over: img)
  }

  // 2. Crop.
  img = img.cropped(to: ci(job.crop))
  img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))

  // 3. Light.
  if job.exposure != 0 { let f = CIFilter.exposureAdjust(); f.inputImage = img; f.ev = job.exposure; img = f.outputImage! }
  if job.highlight != 1 || job.shadow != 0 {
    let f = CIFilter.highlightShadowAdjust(); f.inputImage = img; f.highlightAmount = job.highlight; f.shadowAmount = job.shadow; img = f.outputImage!
  }
  if job.noise > 0 { let f = CIFilter.noiseReduction(); f.inputImage = img; f.noiseLevel = job.noise; f.sharpness = 0.4; img = f.outputImage! }

  // 4. Faces only, capped smoothing: a light blur blended in at <=10% inside a feathered face ellipse.
  if job.smooth > 0 {
    let cg = ctx.createCGImage(img, from: img.extent)!
    let req = VNDetectFaceRectanglesRequest()
    try? VNImageRequestHandler(cgImage: cg).perform([req])
    let W = img.extent.width, HH = img.extent.height
    var mask = CIImage(color: .black).cropped(to: img.extent)
    for face in req.results ?? [] {
      let b = face.boundingBox
      let c = CGPoint(x: b.midX * W, y: b.midY * HH)
      let rad = max(b.width * W, b.height * HH) * 0.55
      let g = CIFilter.radialGradient(); g.center = c; g.radius0 = Float(rad * 0.7); g.radius1 = Float(rad)
      g.color0 = CIColor(red: CGFloat(job.smooth), green: CGFloat(job.smooth), blue: CGFloat(job.smooth)); g.color1 = .black
      let add = CIFilter.additionCompositing(); add.inputImage = g.outputImage!.cropped(to: img.extent); add.backgroundImage = mask; mask = add.outputImage!
    }
    print("\(job.name): \(req.results?.count ?? 0) face(s)")
    let blurred = img.clampedToExtent().applyingGaussianBlur(sigma: 2.5).cropped(to: img.extent)
    let blend = CIFilter.blendWithMask(); blend.inputImage = blurred; blend.backgroundImage = img; blend.maskImage = mask
    img = blend.outputImage!
  }

  // 5. Colour: warm white balance, vibrance/saturation, then the shared cube.
  if job.warmth != 0 {
    let f = CIFilter.temperatureAndTint(); f.inputImage = img
    f.neutral = CIVector(x: 6500, y: 0); f.targetNeutral = CIVector(x: CGFloat(6500 - job.warmth), y: 0)
    img = f.outputImage!
  }
  if job.vibrance != 0 { let f = CIFilter.vibrance(); f.inputImage = img; f.amount = job.vibrance; img = f.outputImage! }
  if job.saturation != 1 { let f = CIFilter.colorControls(); f.inputImage = img; f.saturation = job.saturation; f.brightness = 0; f.contrast = 1; img = f.outputImage! }
  let cube = gradeCube(redDesat: job.redDesat); cube.setValue(img, forKey: kCIInputImageKey); img = cube.outputImage!

  let dest = out.appendingPathComponent(job.name + ".png")
  try ctx.writePNGRepresentation(of: img.cropped(to: img.extent), to: dest, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
  print("wrote \(dest.lastPathComponent) \(Int(img.extent.width))x\(Int(img.extent.height))")
}
