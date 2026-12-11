import SwiftUI
import AppKit
import DictationCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var keyInput = ""
    @State private var keySaveConfirmation: String?
    @State private var showCloudConsent = false
    @State private var showDeleteKeyConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                appearanceCard
                cloudCard
                dataCard
                engineCard
                versionFooter
            }
            .frame(maxWidth: 880)
            .padding(.horizontal, 38)
            .padding(.top, 42)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .alert("¿Activar la revisión de texto en la nube?", isPresented: $showCloudConsent) {
            Button("Cancelar", role: .cancel) {}
            Button("Entiendo, activar") {
                model.setCloudReviewEnabled(true)
            }
        } message: {
            Text("Al activarla, tras la transcripción local de cada audio nuevo se enviarán a la API oficial de DeepSeek (api.deepseek.com) el texto en español y los ID de palabras necesarios para la revisión y las sugerencias de segmentación.\n\nNo se envían el audio original, los fragmentos ni las marcas de tiempo. Sin clave, con la opción desactivada o si la API falla, el dictado local sigue funcionando por completo.")
        }
        .alert("¿Eliminar la clave de DeepSeek guardada?", isPresented: $showDeleteKeyConfirmation) {
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar", role: .destructive) {
                if model.deleteAPIKey() {
                    keySaveConfirmation = "Clave eliminada del llavero local."
                }
            }
        } message: {
            Text("Después de eliminarla, la revisión en la nube se omitirá hasta que introduzcas otra clave. No afecta a los dictados locales.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Text("Ajustes")
                .font(ZFont.pageTitle)
                .foregroundStyle(ZColor.textPrimary)
            Spacer()
            Button {
                model.showSettings = false
            } label: {
                Label("Volver", systemImage: "chevron.left")
            }
            .buttonStyle(AppQuietButtonStyle())
        }
    }

    private var appearanceCard: some View {
        settingsCard(icon: "circle.lefthalf.filled", title: "Apariencia") {
            HStack(spacing: 14) {
                Text("Tema de la interfaz")
                    .font(ZFont.body)
                    .foregroundStyle(ZColor.textPrimary)
                    .frame(width: 110, alignment: .leading)
                Picker("Tema de la interfaz", selection: Binding(
                    get: { model.appearance },
                    set: { model.setAppearance($0) }
                )) {
                    Text("Sistema").tag(AppAppearance.system)
                    Text("Claro").tag(AppAppearance.light)
                    Text("Oscuro").tag(AppAppearance.dark)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 390)
                Spacer()
            }
        }
    }

    private var cloudCard: some View {
        settingsCard(
            icon: "cloud",
            title: "Revisión de texto en la nube (DeepSeek)",
            trailing: {
                Toggle("", isOn: Binding(
                    get: { model.cloudReviewEnabled },
                    set: { enabled in
                        if enabled {
                            showCloudConsent = true
                        } else {
                            model.setCloudReviewEnabled(false)
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(ZColor.accent)
                .accessibilityLabel("Activar la revisión de texto en la nube de DeepSeek")
            }
        ) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(model.keychainHasKey ? ZColor.success : ZColor.textTertiary)
                        .frame(width: 7, height: 7)
                    Text(model.keychainHasKey ? "Clave guardada en el llavero local" : "Sin clave guardada")
                        .font(ZFont.callout.weight(.medium))
                        .foregroundStyle(ZColor.textPrimary)
                    Spacer()
                    if model.cloudReviewEnabled && !model.keychainHasKey {
                        TonePill(text: "Se omitirá la nube", icon: "exclamationmark", tone: .warning)
                    }
                }

                HStack(spacing: 9) {
                    SecureField("Pega tu clave de API de DeepSeek", text: $keyInput)
                        .textFieldStyle(.plain)
                        .font(ZFont.ui(13, design: .monospaced))
                        .foregroundStyle(ZColor.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(ZColor.fieldWash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(ZColor.subtleBorder, lineWidth: 1)
                        }

                    Button("Guardar en el llavero") {
                        if model.saveAPIKey(keyInput) {
                            keyInput = ""
                            keySaveConfirmation = "Guardada en el llavero local."
                        }
                    }
                    .buttonStyle(AppQuietButtonStyle())
                    .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if model.keychainHasKey {
                        Button("Eliminar") {
                            showDeleteKeyConfirmation = true
                        }
                        .buttonStyle(AppQuietButtonStyle())
                    }
                }

                if let keySaveConfirmation {
                    Text(keySaveConfirmation)
                        .font(ZFont.caption)
                        .foregroundStyle(ZColor.success)
                }

                Link("API oficial de DeepSeek", destination: URL(string: "https://api-docs.deepseek.com/")!)
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.accent)
            }
        }
    }

    private var dataCard: some View {
        settingsCard(icon: "internaldrive", title: "Datos") {
            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .foregroundStyle(ZColor.accent)
                Text(model.dataDirectory.path)
                    .font(ZFont.ui(11, design: .monospaced))
                    .foregroundStyle(ZColor.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                Button("Mostrar en Finder") {
                    model.revealDataDirectory()
                }
                .buttonStyle(AppQuietButtonStyle())
            }
        }
    }

    private var engineCard: some View {
        settingsCard(icon: "cpu", title: "Motor de procesamiento local") {
            VStack(spacing: 11) {
                engineRow(title: "Python / Whisper", path: LocalEnvironment.pythonURL()?.path)
                engineRow(title: "FFmpeg", path: LocalEnvironment.ffmpegURL()?.path)
                engineRow(title: "Script de segmentación", path: LocalEnvironment.scriptsDirectory()?.path)
            }
        }
    }

    private var versionFooter: some View {
        Text(versionString)
            .font(ZFont.ui(11, weight: .regular))
            .foregroundStyle(ZColor.textTertiary)
            .padding(.horizontal, 4)
    }

    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }

    @ViewBuilder
    private func settingsCard<Content: View, Trailing: View>(
        icon: String,
        title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(ZColor.accent)
                    .frame(width: 26, height: 26)
                    .background(ZColor.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(title)
                    .font(ZFont.cardTitle)
                    .foregroundStyle(ZColor.textPrimary)
                Spacer(minLength: 12)
                trailing()
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: ZRadius.card, padding: 22)
    }

    private func engineRow(title: String, path: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(path == nil ? ZColor.error : ZColor.success)
                .frame(width: 7, height: 7)
            Text(title)
                .font(ZFont.callout.weight(.medium))
                .foregroundStyle(ZColor.textPrimary)
                .frame(width: 104, alignment: .leading)
            Text(path ?? "No encontrado")
                .font(ZFont.ui(11, design: .monospaced))
                .foregroundStyle(path == nil ? ZColor.error : ZColor.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
    }
}
