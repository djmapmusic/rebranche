// Dessine le fond de la fenêtre du .dmg : « glisse Rebranché vers Applications », avec une flèche,
// et un rappel pour le premier lancement. Produit fond.png (1x) et fond@2x.png (Retina).
// Usage : swift Tools/DMGBackground.swift <dossier>
// La fenêtre fait 640 × 400 points ; les icônes sont placées par release.sh aux mêmes positions.

import AppKit

let outDir = CommandLine.arguments[1]
let W: CGFloat = 640, H: CGFloat = 400
let appCenter = CGPoint(x: 170, y: 190)        // en points, origine en haut à gauche (comme le Finder)
let appsCenter = CGPoint(x: 470, y: 190)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color c: NSColor, centerX: CGFloat, top: CGFloat, width: CGFloat) {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    p.lineBreakMode = .byWordWrapping
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: p,
    ]
    let str = NSAttributedString(string: s, attributes: attrs)
    let r = str.boundingRect(with: NSSize(width: width, height: 200), options: [.usesLineFragmentOrigin])
    // On dessine en coordonnées « haut à gauche » converties.
    str.draw(with: NSRect(x: centerX - width / 2, y: H - top - ceil(r.height), width: width, height: ceil(r.height)),
             options: [.usesLineFragmentOrigin])
}

func draw(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Fond clair, légèrement chaud, avec un dégradé discret
    NSGradient(colors: [color(0xFFFFFF), color(0xFBEFE8)])!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)

    // Titre
    text("Glisse Rebranché dans Applications", size: 19, weight: .semibold, color: color(0x3A2A24),
         centerX: W / 2, top: 30, width: 560)
    text("Drag Rebranché to Applications  ·  Arrastra Rebranché a Aplicaciones", size: 12, weight: .regular,
         color: color(0x8A7068), centerX: W / 2, top: 58, width: 560)

    // Flèche orange entre les deux icônes
    let y = H - appCenter.y
    let x0 = appCenter.x + 78, x1 = appsCenter.x - 78
    let shaft = NSBezierPath()
    shaft.move(to: NSPoint(x: x0, y: y))
    shaft.line(to: NSPoint(x: x1 - 16, y: y))
    shaft.lineWidth = 6
    shaft.lineCapStyle = .round
    let dash: [CGFloat] = [1, 12]
    shaft.setLineDash(dash, count: 2, phase: 0)
    color(0xE5663D).setStroke()
    shaft.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: x1, y: y))
    head.line(to: NSPoint(x: x1 - 20, y: y + 13))
    head.line(to: NSPoint(x: x1 - 20, y: y - 13))
    head.close()
    color(0xE5663D).setFill()
    head.fill()

    // Encadré « premier lancement »
    let box = NSRect(x: 40, y: 22, width: W - 80, height: 74)
    let bp = NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12)
    color(0xFFFFFF, 0.85).setFill()
    bp.fill()
    color(0xE5663D, 0.35).setStroke()
    bp.lineWidth = 1
    bp.stroke()
    text("Premier lancement : si macOS bloque l'app, ouvre Réglages Système → Confidentialité et sécurité, puis clique « Ouvrir quand même ».",
         size: 11.5, weight: .medium, color: color(0x3A2A24), centerX: W / 2, top: H - 96 + 10, width: W - 110)
    text("First launch: if macOS blocks the app, open System Settings → Privacy & Security, then click “Open Anyway”.",
         size: 10.5, weight: .regular, color: color(0x8A7068), centerX: W / 2, top: H - 96 + 46, width: W - 110)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
try draw(scale: 1).write(to: URL(fileURLWithPath: outDir + "/fond.png"))
try draw(scale: 2).write(to: URL(fileURLWithPath: outDir + "/fond@2x.png"))
