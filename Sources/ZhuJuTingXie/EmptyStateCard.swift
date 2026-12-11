import SwiftUI

struct EmptyStateCard: View {
    let title: String
    let importAudio: () -> Void
    let importResults: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            EmptyArtwork()
                .scaleEffect(0.9)
                .frame(height: 96)

            Text(title)
                .font(ZFont.sectionTitle)
                .foregroundStyle(ZColor.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 580)
                .padding(.top, 12)

            HStack(spacing: 10) {
                Button(action: importAudio) {
                    Label("Importar audio", systemImage: "plus")
                }
                .buttonStyle(AppPrimaryButtonStyle())

                Button(action: importResults) {
                    Label("Cargar resultados", systemImage: "folder")
                }
                .buttonStyle(AppQuietButtonStyle())
            }
            .padding(.top, 22)
        }
        .frame(maxWidth: .infinity, minHeight: 312)
        .padding(.vertical, 52)
        .glassCard(radius: ZRadius.panel, padding: 12)
    }
}
