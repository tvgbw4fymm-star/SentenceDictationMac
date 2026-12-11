import SwiftUI
import DictationCore

struct ProcessingView: View {
    let projectID: UUID
    @EnvironmentObject private var model: AppModel

    private var project: AudioProject? { model.project(id: projectID) }
    private var stage: PipelineStageUpdate? { model.liveStage(for: projectID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                stageCard
                if project?.phase == .failed {
                    errorCard
                }
            }
            .frame(maxWidth: 880)
            .padding(.horizontal, 38)
            .padding(.top, 14)
            .padding(.bottom, 38)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text("Procesamiento local")
                        .font(ZFont.eyebrow)
                        .foregroundStyle(ZColor.textTertiary)
                        .textCase(.uppercase)
                        .tracking(0.8)
                    TonePill(text: "Whisper small", icon: "cpu")
                    TonePill(text: "Español", tone: .accent)
                }
                Text(project?.title ?? "Procesando audio")
                    .font(ZFont.pageTitle)
                    .foregroundStyle(ZColor.textPrimary)
                    .lineLimit(2)
                if let source = project?.sourceFileName {
                    Text(source)
                        .font(ZFont.caption)
                        .foregroundStyle(ZColor.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            TonePill(
                text: headerStatus.text,
                icon: headerStatus.icon,
                tone: headerStatus.tone
            )
        }
    }

    private var headerStatus: (text: String, icon: String, tone: TonePill.Tone) {
        switch project?.phase {
        case .processing:
            return ("Procesando", "ellipsis", .accent)
        case .cancelled:
            return ("Cancelado", "pause", .warning)
        case .failed:
            return ("Requiere atención", "exclamationmark.triangle", .warning)
        case .ready, .none:
            return ("Completado", "checkmark", .success)
        }
    }

    private var stageCard: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(ZColor.accentSoft)
                        .frame(width: 54, height: 54)
                    if project?.phase == .processing {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(ZColor.accent)
                    } else {
                        Image(systemName: project?.phase == .failed ? "exclamationmark" : "pause.fill")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(project?.phase == .failed ? ZColor.error : ZColor.textSecondary)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(stageTitle)
                        .font(ZFont.sectionTitle)
                        .foregroundStyle(ZColor.textPrimary)
                    Text(stageDetail)
                        .font(ZFont.body)
                        .foregroundStyle(ZColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if project?.phase == .processing {
                if let fraction = stage?.fraction {
                    VStack(spacing: 7) {
                        ThinProgressBar(value: fraction, height: 6)
                        HStack {
                            Spacer()
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(ZFont.caption.monospacedDigit())
                                .foregroundStyle(ZColor.textTertiary)
                        }
                    }
                }
            }

            stageTimeline

            if project?.phase == .processing {
                HStack {
                    Button {
                        model.cancelProcessing(projectID: projectID)
                    } label: {
                        Label("Cancelar proceso", systemImage: "xmark")
                    }
                    .buttonStyle(AppQuietButtonStyle())
                    .disabled(stage?.stage == "cancelling")
                    .help("Cancelar el procesamiento local")
                    Spacer()
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        model.retryProcessing(projectID: projectID)
                    } label: {
                        Label("Reintentar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                    Button {
                        model.promptForAudioImport()
                    } label: {
                        Label("Cambiar audio", systemImage: "plus")
                    }
                    .buttonStyle(AppQuietButtonStyle())
                    Spacer()
                }
            }
        }
        .glassCard(radius: ZRadius.panel, padding: 26)
    }

    private var stageTimeline: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                let current = currentStepIndex
                let isDone = project?.phase == .ready || index < current
                let isCurrent = project?.phase == .processing && index == current
                HStack(spacing: 0) {
                    VStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .fill(isDone ? ZColor.success : (isCurrent ? ZColor.accent : ZColor.textPrimary.opacity(0.07)))
                                .frame(width: 22, height: 22)
                            if isDone {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            } else if isCurrent {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 7, height: 7)
                            } else {
                                Text("\(index + 1)")
                                    .font(ZFont.ui(9, weight: .semibold))
                                    .foregroundStyle(ZColor.textTertiary)
                            }
                        }
                        Text(step)
                            .font(ZFont.ui(10, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? ZColor.textPrimary : ZColor.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    if index < Self.steps.count - 1 {
                        Rectangle()
                            .fill(isDone ? ZColor.success.opacity(0.55) : ZColor.textPrimary.opacity(0.08))
                            .frame(height: 1)
                            .frame(maxWidth: 28)
                            .offset(y: -10)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fase: \(stageTitle)")
    }

    private var errorCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ZColor.error)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 5) {
                Text(project?.phase == .cancelled ? "Proceso cancelado" : "Proceso local incompleto")
                    .font(ZFont.body.weight(.semibold))
                    .foregroundStyle(ZColor.textPrimary)
                if let errorMessage = project?.errorMessage {
                    Text(errorMessage)
                        .font(ZFont.callout)
                        .foregroundStyle(ZColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer()
        }
        .padding(18)
        .background(ZColor.errorSoft, in: RoundedRectangle(cornerRadius: ZRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ZRadius.card, style: .continuous)
                .strokeBorder(ZColor.error.opacity(0.18), lineWidth: 1)
        }
    }

    private static let steps = ["Preparar", "Cargar modelo", "Transcribir", "Alinear", "Segmentar", "Listo"]

    private var currentStepIndex: Int {
        guard let raw = stage?.stage else { return 0 }
        switch raw {
        case "preparing": return 0
        case "loading_model": return 1
        case "transcribing": return 2
        case "aligning": return 3
        case "splitting": return 4
        case "done": return 5
        default: return 0
        }
    }

    private var stageTitle: String {
        if project?.phase == .cancelled { return "Proceso cancelado" }
        if project?.phase == .failed { return "Problema en el proceso" }
        guard let raw = stage?.stage else { return "Preparando el procesamiento local" }
        switch raw {
        case "preparing": return "Preparando audio y entorno local"
        case "loading_model": return "Cargando modelo Whisper small"
        case "transcribing": return "Transcripción local"
        case "aligning": return "Alineando marcas de tiempo"
        case "splitting": return "Segmentando en español"
        case "done": return "Caché local listo"
        case "cancelling": return "Cancelando"
        default: return "Procesando en local"
        }
    }

    private var stageDetail: String {
        if let error = project?.errorMessage, project?.phase != .processing {
            return error
        }
        guard let raw = stage?.stage else { return "Preparando el audio y el entorno local…" }
        switch raw {
        case "preparing": return "Preparando el audio y el entorno local…"
        case "loading_model": return "Cargando Whisper small…"
        case "transcribing": return "Transcribiendo el audio en este Mac…"
        case "aligning": return "Alineando palabras y marcas de tiempo…"
        case "splitting": return "Dividiendo el texto en frases…"
        case "done": return "Caché local listo."
        case "cancelling": return "Cancelando el procesamiento…"
        default: return "Procesando en local…"
        }
    }
}
