import SwiftUI
import DictationCore

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var isCollapsed: Bool

    var body: some View {
        Group {
            if isCollapsed {
                collapsedRail
            } else {
                expandedSidebar
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var expandedSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                importControl
                collapseButton
            }
            .padding(.horizontal, 14)
            .padding(.top, 50)

            HStack(alignment: .firstTextBaseline) {
                Text("Audio actual")
                    .font(ZFont.eyebrow)
                    .foregroundStyle(ZColor.textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                if model.selectedProject != nil {
                    Image(systemName: "headphones")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ZColor.textTertiary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 9)

            if let project = model.selectedProject {
                CurrentAudioSidebarCard(
                    project: project,
                    liveStage: model.liveStage(for: project.id)
                ) {
                    model.selectProject(project.id)
                }
                .padding(.horizontal, 10)

            } else {
                Text("Aún no hay audio")
                    .font(ZFont.callout.weight(.medium))
                    .foregroundStyle(ZColor.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
            }

            Spacer(minLength: 12)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(ZColor.subtleBorder)
                    .frame(height: 1)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                Button {
                    model.openSettings()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(model.showSettings ? ZColor.accent : ZColor.textSecondary)
                            .frame(width: 20)
                        Text("Ajustes")
                            .font(ZFont.body.weight(.medium))
                            .foregroundStyle(model.showSettings ? ZColor.textPrimary : ZColor.textSecondary)
                        Spacer()
                        if model.cloudReviewEnabled {
                            Image(systemName: "cloud")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(model.keychainHasKey ? ZColor.accent : ZColor.warning)
                                .help(model.keychainHasKey ? "Revisión en la nube activada" : "Revisión en la nube activada, sin clave configurada")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background {
                        if model.showSettings {
                            RoundedRectangle(cornerRadius: ZRadius.control, style: .continuous)
                                .fill(ZColor.selectionWash)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: ZRadius.control))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
                .accessibilityLabel("Ajustes")
                .help("Ajustes")
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var collapsedRail: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isCollapsed = false
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ZColor.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(ZColor.fieldWash, in: Circle())
                    .overlay {
                        Circle().strokeBorder(ZColor.subtleBorder, lineWidth: 1)
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 52)
            .help("Mostrar barra lateral")
            .accessibilityLabel("Mostrar barra lateral")

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var collapseButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) {
                isCollapsed = true
            }
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ZColor.textSecondary)
                .frame(width: 38, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(ZColor.fieldWash)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(ZColor.subtleBorder, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Ocultar barra lateral")
        .accessibilityLabel("Ocultar barra lateral")
    }

    private var importControl: some View {
        Button {
            model.promptForAudioImport()
        } label: {
            HStack(spacing: 9) {
                IllustrationIcon(name: .marketing, fallbackSize: 12)
                    .frame(width: 27, height: 27)
                Text("Importar")
                    .font(ZFont.ui(14, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(ZColor.onAccent)
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(ZColor.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.26), lineWidth: 1)
            }
            .shadow(color: ZColor.accent.opacity(0.14), radius: 10, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(ZColor.accent.opacity(0.28)).interactive(),
                     in: .rect(cornerRadius: 13))
        .accessibilityLabel("Importar audio")
        .help("Importar audio")
    }
}

private struct CurrentAudioSidebarCard: View {
    let project: AudioProject
    let liveStage: PipelineStageUpdate?
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var statusText: String {
        switch project.phase {
        case .ready:
            "Frase \(min(project.currentSentenceIndex + 1, max(1, project.sentences.count))) / \(project.sentences.count) · \(project.submittedCount) completadas"
        case .processing:
            liveStage?.message ?? "Procesando en local…"
        case .failed:
            "Proceso incompleto · toca para ver"
        case .cancelled:
            "Proceso cancelado · toca para ver"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 9) {
                    IllustrationIcon(name: .music, fallbackSize: 13)
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.title)
                            .font(ZFont.callout.weight(.medium))
                            .foregroundStyle(ZColor.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .truncationMode(.middle)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(ZColor.textTertiary)
                        .padding(.top, 5)
                }

                if project.phase == .ready {
                    ThinProgressBar(value: project.progress, height: 3)
                    Text(statusText)
                        .font(ZFont.ui(10, weight: .regular))
                        .foregroundStyle(ZColor.textTertiary)
                        .lineLimit(1)
                } else {
                    HStack(spacing: 6) {
                        if project.phase == .processing {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(ZColor.warning)
                        } else {
                            Image(systemName: "exclamationmark.circle")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(ZColor.warning)
                        }
                        Text(statusText)
                            .font(ZFont.ui(10, weight: .regular))
                            .foregroundStyle(project.phase == .processing ? ZColor.warning : ZColor.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(ZColor.selectionWash)
                if hovering {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(ZColor.hoverWash)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(ZColor.accent.opacity(0.20), lineWidth: 1)
            }
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(ZColor.accent)
                    .frame(width: 2.5, height: 25)
                    .padding(.leading, 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Audio actual, \(project.title), \(statusText)")
        .accessibilityAddTraits(.isButton)
        .help("Abrir el dictado del audio actual")
    }
}
