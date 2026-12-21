// Prépare les images de présentation à partir des captures du mode démo.
//   swift Tools/DemoMedia.swift round <entrée.png> <sortie.png> [x y largeur hauteur]
//       → coins arrondis (comme une fenêtre macOS), recadrage optionnel (en pixels).
//   swift Tools/DemoMedia.swift gif <dossier des images> <sortie.gif> <largeur>
//       → GIF animé en boucle ; les images identiques qui se suivent sont fusionnées.
import AppKit
import ImageIO
import UniformTypeIdentifiers

func load(_ path: String) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fatalError("Image illisible : \(path)") }
    return img
}

/// Redimensionne (largeur donnée) et arrondit les coins.
func rounded(_ img: CGImage, width: Int, radius: CGFloat) -> CGImage {
    let h = Int((Double(img.height) * Double(width) / Double(img.width)).rounded())
    let ctx = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let r = CGRect(x: 0, y: 0, width: width, height: h)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    ctx.draw(img, in: r)
    return ctx.makeImage()!
}

let a = CommandLine.arguments
switch a.count > 1 ? a[1] : "" {
case "round":
    var img = load(a[2])
    if a.count >= 8, let x = Int(a[4]), let y = Int(a[5]), let w = Int(a[6]), let h = Int(a[7]) {
        img = img.cropping(to: CGRect(x: x, y: y, width: w, height: h))!
    }
    let out = rounded(img, width: img.width, radius: CGFloat(img.width) / 34)
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, out, nil)
    CGImageDestinationFinalize(dest)
case "gif":
    let dir = URL(fileURLWithPath: a[2])
    let width = Int(a[4]) ?? 570
    let files = try! FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".png") && !$0.hasPrefix("._") }.sorted()
    // Images successives identiques → une seule, affichée plus longtemps.
    var frames: [(CGImage, Double)] = []
    var lastData: Data?
    for f in files {
        let data = try! Data(contentsOf: dir.appendingPathComponent(f))
        let img = load(dir.appendingPathComponent(f).path)
        let px = NSBitmapImageRep(cgImage: img).representation(using: .bmp, properties: [:])
        if let px, px == lastData, !frames.isEmpty { frames[frames.count - 1].1 += 0.1; continue }
        lastData = px ?? data
        frames.append((rounded(img, width: width, radius: CGFloat(width) / 34), 0.1))
    }
    if !frames.isEmpty { frames[frames.count - 1].1 += 1.5 }   // pause avant de recommencer
    // La fenêtre change de hauteur pendant la démo : toutes les images sur un même canevas, alignées en haut.
    let H = frames.map { $0.0.height }.max() ?? 0
    frames = frames.map { (img, d) in
        let ctx = CGContext(data: nil, width: width, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: H - img.height, width: img.width, height: img.height))
        return (ctx.makeImage()!, d)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for (img, d) in frames {
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: d,
                                                                               kCGImagePropertyGIFUnclampedDelayTime: d]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    print("\(files.count) captures → \(frames.count) images dans le GIF")
default:
    print("Usage : DemoMedia round|gif …")
}
