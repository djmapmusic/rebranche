// Rebranché — mise à jour automatique avec Sparkle (https://sparkle-project.org).
// La liste des versions (appcast.xml) est sur GitHub ; chaque version est signée avec une clé
// qui reste dans le trousseau du Mac de l'auteur. Une version mal signée est refusée.

import Foundation
import Combine
import Sparkle

@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    private var controller: SPUStandardUpdaterController?
    private var bag = Set<AnyCancellable>()
    @Published var canCheck = false

    override init() {
        super.init()
        guard !Store.demo else { canCheck = true; return }      // jamais en mode démo (affiché comme actif)
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        controller = c
        c.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] v in self?.canCheck = v }
            .store(in: &bag)
    }

    func checkNow() { controller?.checkForUpdates(nil) }

    /// Recherche automatique (une fois par jour).
    var automatic: Bool {
        get { Store.demo || (controller?.updater.automaticallyChecksForUpdates ?? false) }
        set { controller?.updater.automaticallyChecksForUpdates = newValue; objectWillChange.send() }
    }

    /// Pour les tests seulement : une autre liste de versions
    /// (defaults write io.github.djmapmusic.rebranche testFeedURL <adresse>).
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UserDefaults.standard.string(forKey: "testFeedURL")
    }
}
