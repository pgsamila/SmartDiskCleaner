//
//  CircularProgressView.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Smooth circular pulsing progress ring with a clockwise orbiting indicator beacon.
struct CircularProgressView: View {
    @Environment(\.colorScheme) private var colorScheme

    let progress: Double
    let title: String
    let subtitle: String
    var diameter: CGFloat = 206
    var accentColors: [Color] = [SmartDiskTheme.amberGlowStart, SmartDiskTheme.amberGlowEnd]

    @State private var pulseExpanded = false

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var percentageText: String {
        "\(Int((clampedProgress * 100).rounded()))%"
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let elapsed = context.date.timeIntervalSinceReferenceDate
            let orbitDegrees = (elapsed.truncatingRemainder(dividingBy: 2.8) / 2.8) * 360.0

            ZStack {
                // Soft ambient pulse halo
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                accentColors.first?.opacity(colorScheme == .dark ? 0.24 : 0.18) ?? .clear,
                                .clear
                            ],
                            center: .center,
                            startRadius: diameter * 0.32,
                            endRadius: diameter * 0.72
                        )
                    )
                    .frame(width: diameter * 1.38, height: diameter * 1.38)
                    .scaleEffect(pulseExpanded ? 1.05 : 0.95)
                    .opacity(pulseExpanded ? 0.95 : 0.65)

                // Pulsing outer ripple ring
                Circle()
                    .stroke(
                        (accentColors.first ?? SmartDiskTheme.amberAccent)
                            .opacity(pulseExpanded ? 0.08 : 0.28),
                        lineWidth: 1.5
                    )
                    .frame(width: diameter + 22, height: diameter + 22)
                    .scaleEffect(pulseExpanded ? 1.08 : 0.97)

                // Frosted core circle
                Circle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.75))
                    .frame(width: diameter - 16, height: diameter - 16)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08), radius: 18, y: 8)

                // Background ring track
                Circle()
                    .stroke(
                        colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08),
                        lineWidth: 7
                    )
                    .frame(width: diameter, height: diameter)

                // Determinate progress arc
                Circle()
                    .trim(from: 0, to: max(0.03, clampedProgress))
                    .stroke(
                        AngularGradient(
                            colors: accentColors + [accentColors.first ?? SmartDiskTheme.amberAccent],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .frame(width: diameter, height: diameter)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: (accentColors.first ?? SmartDiskTheme.amberAccent).opacity(0.45), radius: 8)
                    .animation(.easeOut(duration: 0.25), value: clampedProgress)

                // Clockwise orbiting radar sweep + glowing beacon dot
                ZStack {
                    Circle()
                        .trim(from: 0.0, to: 0.16)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    .clear,
                                    (accentColors.first ?? SmartDiskTheme.amberAccent).opacity(0.75)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round)
                        )
                        .frame(width: diameter, height: diameter)
                        .rotationEffect(.degrees(-90 - 58))

                    Circle()
                        .fill(Color.white)
                        .frame(width: 11, height: 11)
                        .overlay(
                            Circle()
                                .stroke(accentColors.last ?? SmartDiskTheme.amberGlowEnd, lineWidth: 2.5)
                        )
                        .shadow(color: (accentColors.first ?? SmartDiskTheme.amberAccent).opacity(0.95), radius: 7)
                        .offset(y: -diameter / 2)
                }
                .rotationEffect(.degrees(orbitDegrees))

                // Central text stack
                VStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text(percentageText)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(
                            LinearGradient(
                                colors: accentColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .padding(.top, 4)
                }
            }
        }
        .frame(width: diameter + 48, height: diameter + 48)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulseExpanded = true
            }
        }
    }
}

#Preview {
    ZStack {
        FrostedWindowBackground()
        CircularProgressView(
            progress: 0.42,
            title: "Scanning…",
            subtitle: "Please wait"
        )
    }
    .frame(width: 400, height: 340)
}
