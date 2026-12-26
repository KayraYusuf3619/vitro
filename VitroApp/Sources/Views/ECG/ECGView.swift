import SwiftUI

struct ECGView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onAskCoach: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selectedRecording: ECGRecording?

    private var isRecording: Bool { ble.isMeasuringECG }
    private var activeSamples: [Double] {
        if isRecording || !ble.liveECGSamples.isEmpty {
            return ble.liveECGSamples
        }
        return store.ecgRecordings.first?.waveformMillivolts.prefix(500).map { $0 } ?? []
    }
    private var traceColor: Color {
        if isRecording && ble.ecgLeadOff {
            return WhoopTheme.recoveryYellow
        }
        return WhoopTheme.recoveryGreen
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            LinearGradient(
                colors: [traceColor.opacity(0.12), WhoopTheme.bgPrimary.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 260)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        oscilloscopeCard

                        liveTelemetryRow

                        instructionAndActionCard

                        if let latest = ble.lastCompletedECG ?? store.ecgRecordings.first {
                            latestResultCard(latest)
                        }

                        historySection

                        disclaimerFooter

                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
        }
        .onDisappear {
            if ble.isMeasuringECG {
                ble.stopECG()
            }
        }
        .sheet(item: $selectedRecording) { rec in
            ECGRecordingDetailSheet(
                recording: rec,
                onAskCoach: { prompt in
                    selectedRecording = nil
                    dismiss()
                    onAskCoach(prompt)
                },
                onDelete: {
                    store.deleteECGRecording(id: rec.id)
                    selectedRecording = nil
                }
            )
        }
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                Text("HEART SCREENER • ECG")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
            }
            Spacer()
            Text(ble.connectionState == .connected ? "LIVE BAND" : (store.isDemoMode ? "PREVIEW" : "OFFLINE"))
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.1)
                .foregroundColor(ble.connectionState == .connected ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(WhoopTheme.bgElevated)
                .clipShape(Capsule())

            Button {
                WhoopTheme.hapticLight()
                if ble.isMeasuringECG { ble.stopECG() }
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(WhoopTheme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: - 60fps Millimeter-Grid Oscilloscope

    private var oscilloscopeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("25 mm/s  •  10 mm/mV  •  \(ble.ecgSamplingRateHz) Hz")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(WhoopTheme.textMuted)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(isRecording ? (ble.ecgLeadOff ? WhoopTheme.recoveryYellow : WhoopTheme.recoveryGreen) : WhoopTheme.textMuted)
                        .frame(width: 6, height: 6)
                    Text(leadStatusText)
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1.0)
                        .foregroundColor(isRecording ? (ble.ecgLeadOff ? WhoopTheme.recoveryYellow : WhoopTheme.recoveryGreen) : WhoopTheme.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.05))
                .clipShape(Capsule())
            }

            ECGOscilloscopeCanvas(samples: activeSamples, lineColor: traceColor, isLive: isRecording)
                .frame(height: 196)
                .background(Color(hex: 0x070A0F))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.9)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // 30-second progress strip
            VStack(spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(WhoopTheme.bgElevated)
                            .frame(height: 5)
                        Capsule()
                            .fill(traceColor)
                            .frame(width: geo.size.width * CGFloat(Double(ble.ecgProgress) / 100.0), height: 5)
                            .animation(.linear(duration: 0.12), value: ble.ecgProgress)
                    }
                }
                .frame(height: 5)

                HStack {
                    Text(ble.ecgStatusMessage.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.0)
                        .foregroundColor(WhoopTheme.textMuted)
                        .lineLimit(1)
                    Spacer()
                    Text("\(ble.ecgProgress)%")
                        .font(.system(size: 10.5, weight: .heavy).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(traceColor)
                }
            }
        }
        .whoopCard(cornerRadius: 18, padding: 14, accent: traceColor)
    }

    private var leadStatusText: String {
        if !isRecording { return "READY" }
        return ble.ecgLeadOff ? "TOUCH ELECTRODE" : "LEAD CONNECTED"
    }

    // MARK: - Live Telemetry Strip

    private var liveTelemetryRow: some View {
        let displayHR = ble.ecgLiveHeartRate ?? store.ecgRecordings.first?.averageBPM
        let displayHRV = ble.ecgLiveHRV ?? store.ecgRecordings.first?.hrvMs
        let displayQTc = ble.ecgLiveQTc ?? store.ecgRecordings.first?.qtcMs
        let displayRR = ble.ecgLiveRespRate ?? store.ecgRecordings.first?.respiratoryRate

        return HStack(spacing: 8) {
            ecgTile(label: "BPM", value: displayHR.map { "\($0)" } ?? "—", color: WhoopTheme.recoveryRed)
            ecgTile(label: "HRV", value: displayHRV.map { "\($0) ms" } ?? "—", color: WhoopTheme.recoveryGreen)
            ecgTile(label: "QTc", value: displayQTc.map { "\($0) ms" } ?? "—", color: WhoopTheme.strainBlue)
            ecgTile(label: "RESP", value: displayRR.map { "\($0)/m" } ?? "—", color: WhoopTheme.stressCyan)
        }
    }

    private func ecgTile(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(1.1)
                .foregroundColor(WhoopTheme.textMuted)
            Text(value)
                .font(.system(size: 16.5, weight: .semibold).width(.condensed))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(WhoopTheme.bgCard)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Instruction & Start/Stop CTA

    private var instructionAndActionCard: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                    .padding(.top, 2)
                Text("Wear the band snugly and hold a finger from your opposite hand steadily on the side metal electrode for 30 seconds.")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                WhoopTheme.hapticLight()
                if isRecording {
                    ble.stopECG()
                } else {
                    ble.startECG()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isRecording ? "stop.fill" : "waveform.path.ecg")
                        .font(.system(size: 13, weight: .black))
                    Text(isRecording ? "STOP RECORDING" : "START 30s ECG")
                        .font(.system(size: 12, weight: .heavy))
                        .tracking(1.4)
                }
                .foregroundColor(isRecording ? WhoopTheme.textPrimary : WhoopTheme.bgPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(isRecording ? WhoopTheme.recoveryRed : WhoopTheme.recoveryGreen)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }

    // MARK: - Latest Result & AI Coach Handoff

    private func latestResultCard(_ rec: ECGRecording) -> some View {
        let badgeColor = rhythmColor(rec.classification)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LATEST RESULT")
                    .whoopHeader()
                Spacer()
                Text(rec.classification.shortBadge)
                    .font(.system(size: 9.5, weight: .heavy))
                    .tracking(1.1)
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(badgeColor)
                    .clipShape(Capsule())
            }

            Text(rec.classification.explanation)
                .font(.system(size: 12))
                .foregroundColor(WhoopTheme.textSecondary)

            Button {
                WhoopTheme.hapticLight()
                let prompt = "Analyze my latest ECG recording: \(rec.classification.rawValue), Average \(rec.averageBPM) BPM, HRV \(rec.hrvMs.map { "\($0) ms" } ?? "n/a"), QTc \(rec.qtcMs.map { "\($0) ms" } ?? "n/a"), Respiratory Rate \(rec.respiratoryRate.map { "\($0)/min" } ?? "n/a"). Evaluate alongside today's recovery metrics."
                dismiss()
                onAskCoach(prompt)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                    Text("ASK VITRO COACH TO ANALYZE")
                        .font(.system(size: 10.5, weight: .heavy))
                        .tracking(1.2)
                        .foregroundColor(WhoopTheme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(WhoopTheme.bgElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(WhoopTheme.recoveryGreen.opacity(0.32), lineWidth: 0.85)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }

    // MARK: - Recording History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RECORDING HISTORY")
                    .whoopHeader()
                Spacer()
                Text("\(store.ecgRecordings.count) SAVED")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            if store.ecgRecordings.isEmpty {
                Text("No ECG recordings yet. Tap START 30s ECG to capture your first lead-I waveform.")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textMuted)
                    .padding(.vertical, 8)
            } else {
                ForEach(store.ecgRecordings) { rec in
                    Button {
                        WhoopTheme.hapticLight()
                        selectedRecording = rec
                    } label: {
                        HStack(spacing: 12) {
                            ECGOscilloscopeCanvas(
                                samples: Array(rec.waveformMillivolts.prefix(240)),
                                lineColor: rhythmColor(rec.classification),
                                isLive: false,
                                compact: true
                            )
                            .frame(width: 78, height: 42)
                            .background(Color(hex: 0x070A0F))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(rec.classification.shortBadge)
                                    .font(.system(size: 11, weight: .heavy))
                                    .tracking(0.8)
                                    .foregroundColor(rhythmColor(rec.classification))
                                Text("\(rec.averageBPM) BPM • \(rec.durationSeconds)s • \(rec.timestamp.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 10.5).width(.condensed))
                                    .foregroundColor(WhoopTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(WhoopTheme.textMuted)
                        }
                        .padding(10)
                        .background(WhoopTheme.bgCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var disclaimerFooter: some View {
        Text("For informational wellness purposes only; not intended for medical diagnosis or treatment. Consult a healthcare professional if you feel chest pain or irregular rhythm.")
            .font(.system(size: 10.5))
            .foregroundColor(WhoopTheme.textMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.top, 4)
    }

    private func rhythmColor(_ c: ECGRhythmClassification) -> Color {
        switch c {
        case .sinusRhythm: return WhoopTheme.recoveryGreen
        case .bradycardia: return WhoopTheme.strainBlue
        case .tachycardia: return WhoopTheme.recoveryRed
        case .inconclusive: return WhoopTheme.recoveryYellow
        }
    }
}

// MARK: - Reusable Millimeter-Grid ECG Oscilloscope Canvas

struct ECGOscilloscopeCanvas: View {
    let samples: [Double]
    let lineColor: Color
    var isLive: Bool = false
    var compact: Bool = false

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let midY = h * 0.54

            if !compact {
                // 1mm minor grid
                let minor: CGFloat = 8
                var minorPath = Path()
                var x: CGFloat = 0
                while x <= w {
                    minorPath.move(to: CGPoint(x: x, y: 0))
                    minorPath.addLine(to: CGPoint(x: x, y: h))
                    x += minor
                }
                var y: CGFloat = 0
                while y <= h {
                    minorPath.move(to: CGPoint(x: 0, y: y))
                    minorPath.addLine(to: CGPoint(x: w, y: y))
                    y += minor
                }
                context.stroke(minorPath, with: .color(Color(hex: 0x3B1D24).opacity(0.30)), lineWidth: 0.5)

                // 5mm major grid
                let major: CGFloat = 40
                var majorPath = Path()
                var mx: CGFloat = 0
                while mx <= w {
                    majorPath.move(to: CGPoint(x: mx, y: 0))
                    majorPath.addLine(to: CGPoint(x: mx, y: h))
                    mx += major
                }
                var my: CGFloat = 0
                while my <= h {
                    majorPath.move(to: CGPoint(x: 0, y: my))
                    majorPath.addLine(to: CGPoint(x: w, y: my))
                    my += major
                }
                context.stroke(majorPath, with: .color(Color(hex: 0x5C2A35).opacity(0.45)), lineWidth: 0.8)
            }

            // Center baseline
            var baseLine = Path()
            baseLine.move(to: CGPoint(x: 0, y: midY))
            baseLine.addLine(to: CGPoint(x: w, y: midY))
            context.stroke(baseLine, with: .color(Color.white.opacity(compact ? 0.08 : 0.14)), lineWidth: 0.7)

            guard samples.count >= 2 else { return }

            let visible = samples
            let scaleY = (h * (compact ? 0.36 : 0.34))
            var path = Path()
            let count = visible.count
            for i in 0..<count {
                let px = w * CGFloat(i) / CGFloat(max(1, count - 1))
                let mv = max(-2.2, min(2.2, visible[i]))
                let py = midY - CGFloat(mv / 1.45) * scaleY
                let pt = CGPoint(x: px, y: py)
                if i == 0 {
                    path.move(to: pt)
                } else {
                    path.addLine(to: pt)
                }
            }

            // Subtle phosphor glow + crisp primary trace
            if !compact {
                context.stroke(path, with: .color(lineColor.opacity(0.28)), lineWidth: 4.5)
            }
            context.stroke(path, with: .color(lineColor), lineWidth: compact ? 1.4 : 2.0)

            // Live sweeping endpoint dot
            if isLive, let last = visible.last {
                let ly = midY - CGFloat(max(-2.2, min(2.2, last)) / 1.45) * scaleY
                let dotRect = CGRect(x: w - 4.5, y: ly - 4.5, width: 9, height: 9)
                context.fill(Path(ellipseIn: dotRect), with: .color(Color.white))
            }
        }
    }
}

// MARK: - Full Waveform Replay Sheet

struct ECGRecordingDetailSheet: View {
    let recording: ECGRecording
    let onAskCoach: (String) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    Text(recording.classification.shortBadge)
                        .whoopHeader(color: WhoopTheme.recoveryGreen, size: 12)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("DONE")
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(1.3)
                            .foregroundColor(WhoopTheme.bgPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(WhoopTheme.textPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text(recording.timestamp.formatted(date: .long, time: .shortened))
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: true) {
                    ECGOscilloscopeCanvas(
                        samples: recording.waveformMillivolts,
                        lineColor: WhoopTheme.recoveryGreen,
                        isLive: false
                    )
                    .frame(width: max(360, CGFloat(recording.waveformMillivolts.count) * 0.55), height: 220)
                    .background(Color(hex: 0x070A0F))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(spacing: 10) {
                    detailStat("AVG HR", "\(recording.averageBPM) BPM")
                    detailStat("HRV", recording.hrvMs.map { "\($0) ms" } ?? "—")
                    detailStat("QTc", recording.qtcMs.map { "\($0) ms" } ?? "—")
                    detailStat("RESP", recording.respiratoryRate.map { "\($0)/m" } ?? "—")
                }

                Button {
                    let prompt = "Analyze my detailed ECG recording: \(recording.classification.rawValue), \(recording.durationSeconds)s, \(recording.averageBPM) BPM, HRV \(recording.hrvMs.map { "\($0) ms" } ?? "n/a"), QTc \(recording.qtcMs.map { "\($0) ms" } ?? "n/a")."
                    onAskCoach(prompt)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text("ANALYZE WITH VITRO COACH")
                            .font(.system(size: 11, weight: .heavy))
                            .tracking(1.3)
                    }
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(WhoopTheme.recoveryGreen)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Text("DELETE RECORDING")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(WhoopTheme.recoveryRed)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
        }
    }

    private func detailStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.0)
                .foregroundColor(WhoopTheme.textMuted)
            Text(value)
                .font(.system(size: 15, weight: .heavy).width(.condensed))
                .monospacedDigit()
                .foregroundColor(WhoopTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(WhoopTheme.bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
