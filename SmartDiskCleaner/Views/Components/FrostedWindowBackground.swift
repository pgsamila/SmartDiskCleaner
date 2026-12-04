//
//  FrostedWindowBackground.swift
//  SmartDiskCleaner
//

import SwiftUI

/// Shared cozy macOS Sonoma/Sequoia visual tokens inspired by the SmartDiskCleaner designs.
enum SmartDiskTheme {
    static let amberGlowStart = Color(red: 0.99, green: 0.72, blue: 0.34)
    static let amberGlowEnd = Color(red: 0.95, green: 0.48, blue: 0.24)
    static let amberAccent = Color(red: 0.94, green: 0.62, blue: 0.24)

    static let dangerStart = Color(red: 0.95, green: 0.34, blue: 0.32)
    static let dangerEnd = Color(red: 0.80, green: 0.18, blue: 0.22)

    static let successStart = Color(red: 0.26, green: 0.82, blue: 0.52)
    static let successEnd = Color(red: 0.14, green: 0.66, blue: 0.44)

    static var amberGradient: LinearGradient {
        LinearGradient(
            colors: [amberGlowStart, amberGlowEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var dangerGradient: LinearGradient {
        LinearGradient(
            colors: [dangerStart, dangerEnd],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var successGradient: LinearGradient {
        LinearGradient(
            colors: [successStart, successEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Cozy frosted-glass macOS window backdrop adapting smoothly between dark and light appearances.
struct FrostedWindowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var ambientIntensity: Double = 1.0

    var body: some View {
        ZStack {
            // Base tonal wash underneath the frosted glass
            LinearGradient(
                colors: baseGradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle warm amber bloom behind center controls
            RadialGradient(
                colors: [
                    SmartDiskTheme.amberGlowStart.opacity((colorScheme == .dark ? 0.14 : 0.12) * ambientIntensity),
                    SmartDiskTheme.amberGlowEnd.opacity((colorScheme == .dark ? 0.05 : 0.04) * ambientIntensity),
                    .clear
                ],
                center: UnitPoint(x: 0.5, y: 0.44),
                startRadius: 20,
                endRadius: 340
            )

            // Secondary cool slate ambient vignette in opposite corners
            RadialGradient(
                colors: [
                    Color(red: 0.28, green: 0.36, blue: 0.52).opacity(colorScheme == .dark ? 0.18 : 0.08),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 380
            )

            // Native macOS frosted glass layer
            Rectangle()
                .fill(.ultraThinMaterial)
        }
        .ignoresSafeArea()
    }

    private var baseGradientColors: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.16, green: 0.18, blue: 0.23),
                Color(red: 0.12, green: 0.13, blue: 0.17)
            ]
        } else {
            return [
                Color(red: 0.94, green: 0.95, blue: 0.97),
                Color(red: 0.89, green: 0.91, blue: 0.94)
            ]
        }
    }
}

/// Subtle elevated frosted card container used across modals and summary panels.
struct FrostedCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.65))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                                lineWidth: 1
                            )
                    )
            )
    }
}

extension View {
    func frostedCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(FrostedCardModifier(cornerRadius: cornerRadius))
    }
}

#Preview {
    FrostedWindowBackground()
        .frame(width: 800, height: 540)
}
