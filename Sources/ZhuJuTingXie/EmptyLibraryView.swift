import SwiftUI

struct EmptyLibraryView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    Text("Dictado")
                        .font(ZFont.pageTitle)
                        .foregroundStyle(ZColor.textPrimary)
                    Spacer(minLength: 12)
                }
                .frame(minHeight: 38, alignment: .top)

                EmptyStateCard(
                    title: "Convierte un audio en frases para escuchar y escribir",
                    importAudio: { model.promptForAudioImport() },
                    importResults: { model.promptForExistingResultsImport() }
                )
            }
            .frame(maxWidth: 920)
            .padding(.horizontal, 34)
            .padding(.top, 14)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
    }
}
