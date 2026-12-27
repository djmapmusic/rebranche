// Pose une image comme icône Finder d'un fichier (sert au lien « Aide » du .dmg).
// Usage : swift Tools/SetIcon.swift <image.png> <fichier>
import AppKit
let args = CommandLine.arguments
guard args.count == 3, let img = NSImage(contentsOfFile: args[1]) else { print("usage: SetIcon <png> <fichier>"); exit(1) }
exit(NSWorkspace.shared.setIcon(img, forFile: args[2], options: []) ? 0 : 1)
