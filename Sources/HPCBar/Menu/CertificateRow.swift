import HPCBarCore
import SwiftUI

/// The row of a card about the cluster's SSH certificate. Nil means none was found.
struct CertificateRow: View {
    let certificate: CertificateValidity?
    let now: Date

    var body: some View {
        switch certificate {
        case .forever:
            Label("Certificate does not expire", systemImage: "key").font(.callout)
        case .until(let expiry) where expiry > now:
            Label("Certificate expires \(Phrases.relative(expiry, to: now))", systemImage: "key")
                .font(.callout)
                .foregroundStyle(expiry.timeIntervalSince(now) < 3600 ? .orange : .primary)
        case .until:
            Label("Certificate expired", systemImage: "key.slash").font(.callout).foregroundStyle(.red)
        case nil:
            Label("Certificate not found", systemImage: "key.slash").font(.callout).foregroundStyle(.secondary)
        }
    }
}
