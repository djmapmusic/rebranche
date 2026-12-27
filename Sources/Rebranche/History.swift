// Rebranché — fenêtre Historique : déconnexions, reconnexions et réveils, par serveur.
// L'historique reste sur ce Mac (300 événements au plus).

import SwiftUI
import RebrancheCore

struct HistoryView: View {
    @EnvironmentObject var s: Store
    @State private var filter = ""            // "" = tous les serveurs
    @State private var confirmClear = false

    private var events: [HistoryEvent] {
        filter.isEmpty ? s.history : s.history.filter { $0.server == filter }
    }

    /// Serveurs présents dans l'historique ou dans la liste.
    private var serverChoices: [(id: String, name: String)] {
        var seen = Set<String>(); var out: [(String, String)] = []
        for srv in s.servers where seen.insert(srv.id).inserted { out.append((srv.id, srv.name)) }
        for e in s.history where seen.insert(e.server).inserted { out.append((e.server, e.serverName)) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Résumé par serveur : voyant et déconnexions des 7 derniers jours
            VStack(alignment: .leading, spacing: 6) {
                ForEach(s.servers) { srv in
                    HStack(spacing: 8) {
                        HealthDot(health: s.health(srv), drops: s.drops(srv, days: 1))
                        Text(verbatim: srv.name).fontWeight(.semibold)
                        Spacer()
                        let n = s.drops(srv, days: 7)
                        Text(n == 0 ? String(localized: "Aucune déconnexion en 7 jours")
                                    : String(localized: "\(n) déconnexion(s) en 7 jours"))
                            .font(.caption).foregroundStyle(n == 0 ? Color.secondary : Color.orange)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))

            HStack {
                Picker("Serveur", selection: $filter) {
                    Text("Tous les serveurs").tag("")
                    ForEach(serverChoices, id: \.id) { c in Text(verbatim: c.name).tag(c.id) }
                }
                .fixedSize()
                Spacer()
                Button("Effacer l'historique…") { confirmClear = true }
                    .disabled(s.history.isEmpty)
            }

            if events.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal").font(.largeTitle).foregroundStyle(Color.rebranche)
                    Text("Rien à signaler").font(.headline)
                    Text("Les déconnexions et reconnexions apparaîtront ici.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                List(events) { e in HistoryRow(event: e) }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                    .frame(minHeight: 260)
            }
        }
        .padding(16)
        .frame(width: 520, height: 460)
        .confirmationDialog("Effacer tout l'historique ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { s.clearHistory() }
        }
    }
}

struct HistoryRow: View {
    let event: HistoryEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: text)
                Text(verbatim: event.serverName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(event.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch event.kind {
        case .lost: "bolt.horizontal.circle"
        case .restored: "checkmark.circle.fill"
        case .silent: "eject.circle"
        case .serverDown: "xmark.octagon"
        case .serverUp: "arrow.up.circle"
        case .wake: "power.circle"
        case .failed: "exclamationmark.arrow.circlepath"
        }
    }

    private var color: Color {
        switch event.kind {
        case .lost, .silent, .failed: .orange
        case .serverDown: .red
        case .restored, .serverUp: .green
        case .wake: Color.rebranche
        }
    }

    private var text: String {
        let sh = event.share ?? ""
        switch event.kind {
        case .lost: return String(localized: "« \(sh) » déconnecté")
        case .restored: return String(localized: "« \(sh) » reconnecté automatiquement")
        case .silent: return String(localized: "« \(sh) » démonté : le serveur ne répondait plus")
        case .serverDown: return String(localized: "Le serveur ne répond plus")
        case .serverUp: return String(localized: "Le serveur répond de nouveau")
        case .wake: return String(localized: "Signal de réveil envoyé")
        case .failed: return String(localized: "« \(sh) » : reconnexion ratée, Rebranché réessaiera")
        }
    }
}
