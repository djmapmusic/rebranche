// Dessine le fond de la fenêtre du .dmg : « glisse Rebranché vers Applications », avec une flèche,
// et un encadré qui pointe vers le lien « Aide » (guide pas à pas du premier lancement).
// Produit fond.png (1x), fond@2x.png (Retina) et aide.png (icône du lien d'aide).
// Usage : swift Tools/DMGBackground.swift <dossier>
// La fenêtre fait 640 × 400 points ; les icônes sont placées par release.sh aux mêmes positions.

import AppKit

let outDir = CommandLine.arguments[1]
let W: CGFloat = 640, H: CGFloat = 400
let appCenter = CGPoint(x: 170, y: 172)        // en points, origine en haut à gauche (comme le Finder)
let appsCenter = CGPoint(x: 470, y: 172)
let helpCenter = CGPoint(x: 540, y: 300)       // lien « Aide », dans le coin bas droit

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color c: NSColor, centerX: CGFloat, top: CGFloat, width: CGFloat,
          align: NSTextAlignment = .center) {
    let p = NSMutableParagraphStyle()
    p.alignment = align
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
    let x0 = appCenter.x + 70, x1 = appsCenter.x - 70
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

    // Encadré « premier lancement », qui pointe vers le lien « Aide » à droite
    let box = NSRect(x: 30, y: 30, width: 420, height: 96)   // y depuis le bas
    let bp = NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12)
    color(0xFFFFFF, 0.85).setFill()
    bp.fill()
    color(0xE5663D, 0.35).setStroke()
    bp.lineWidth = 1
    bp.stroke()
    let left = box.minX + 18, tw = box.width - 36, cx = left + tw / 2
    text("Premier lancement : macOS bloque l'app ?", size: 12.5, weight: .semibold, color: color(0x3A2A24),
         centerX: cx, top: H - box.maxY + 12, width: tw, align: .left)
    text("Double-clique « Aide » pour le guide pas à pas, avec un bouton qui ouvre les bons réglages.",
         size: 11.5, weight: .regular, color: color(0x3A2A24), centerX: cx, top: H - box.maxY + 31, width: tw, align: .left)
    text("First launch blocked? Double-click “Aide · Help” for the step-by-step guide.  ·  ¿Bloqueada? Abre “Aide · Help”.",
         size: 10, weight: .regular, color: color(0x8A7068), centerX: cx, top: H - box.maxY + 63, width: tw, align: .left)
    // Petite flèche de l'encadré vers l'icône d'aide
    let ay = H - helpCenter.y
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: box.maxX + 8, y: ay))
    arrow.line(to: NSPoint(x: helpCenter.x - 52, y: ay))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.setLineDash(dash, count: 2, phase: 0)
    color(0xE5663D).setStroke()
    arrow.stroke()
    let tip = NSBezierPath()
    tip.move(to: NSPoint(x: helpCenter.x - 44, y: ay))
    tip.line(to: NSPoint(x: helpCenter.x - 56, y: ay + 8))
    tip.line(to: NSPoint(x: helpCenter.x - 56, y: ay - 8))
    tip.close()
    color(0xE5663D).setFill()
    tip.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
try draw(scale: 1).write(to: URL(fileURLWithPath: outDir + "/fond.png"))
try draw(scale: 2).write(to: URL(fileURLWithPath: outDir + "/fond@2x.png"))

// Icône du lien « Aide » : carré orange arrondi, point d'interrogation blanc (même style que l'icône de l'app).
func helpIcon() -> Data {
    let S: CGFloat = 512
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: 50, y: 50, width: S - 100, height: S - 100)
    NSGradient(colors: [color(0xF08A5D), color(0xD9542B)])!.draw(in: NSBezierPath(roundedRect: r, xRadius: 92, yRadius: 92), angle: -90)
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let q = NSAttributedString(string: "?", attributes: [.font: NSFont.systemFont(ofSize: 290, weight: .heavy),
                                                          .foregroundColor: NSColor.white, .paragraphStyle: p])
    let qh = q.boundingRect(with: NSSize(width: S, height: S), options: [.usesLineFragmentOrigin]).height
    q.draw(with: NSRect(x: 0, y: (S - qh) / 2 + 6, width: S, height: qh), options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try helpIcon().write(to: URL(fileURLWithPath: outDir + "/aide.png"))
