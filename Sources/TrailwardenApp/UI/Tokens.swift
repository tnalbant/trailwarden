// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// Design tokens.
///
/// Apple's system palette does the heavy lifting: every colour here is either a
/// semantic AppKit colour (so light/dark/contrast modes follow the system) or a
/// dynamic pair tuned for the warm "paper" identity. Typography uses the system
/// faces — SF Pro for text, New York for the serif voice, SF Mono for code — so
/// it renders correctly on every Mac and in both appearances.
enum Tokens {
    enum Palette {
        static let paper = color(.paper)
        static let surface = color(.surface)
        static let ink = color(.ink)
        static let secondary = color(.secondary)
        static let tertiary = color(.tertiary)
        /// Terracotta for marks only (dots, bars, strips, fills). Text, symbols
        /// and control tints use `accentText`.
        static let accent = color(.accent)
        /// The accent that meets 4.5:1 as text on paper and surface: Paper's tuned
        /// terracotta, or the system accent moved just enough to read.
        static let accentText = color(.accentText)
        static let hairline = color(.hairline)
        static let selection = color(.selection)
        static let diffAddition = color(.diffAddition)
        static let diffRemoval = color(.diffRemoval)
        static let diffHeader = color(.diffHeader)

        /// Text that sits on an `accentText` fill. Paper uses its page colour; the
        /// macOS theme uses black or white, whichever reads on the accent the
        /// reader picked: white on a yellow fill did not.
        static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
            switch ThemeStore.current {
            case .paper:
                return nsColor(paperPage(appearance))
            case .macOS:
                let fill = readableSystem(.controlAccent, in: appearance)
                return nsColor(PaletteSpec.textOn(fill))
            }
        })

        /// One clearly different hue per agent, calm like the rest of the palette;
        /// Claude keeps the terracotta accent. Shared by every chart that names agents.
        static func agent(_ agent: Agent) -> Color {
            switch agent {
            case .claudeCode: accent
            case .codex: dynamic(light: hex(0x2F7F86), dark: hex(0x5CB8BF))
            case .opencode: dynamic(light: hex(0x3E63B8), dark: hex(0x7B9CE8))
            case .gemini: dynamic(light: hex(0x7A58B0), dark: hex(0xB394E0))
            case .hermes: dynamic(light: hex(0x5F8A2E), dark: hex(0xA0C46A))
            case .cursor: dynamic(light: hex(0xB8861A), dark: hex(0xE6C253))
            case .copilot: dynamic(light: hex(0xB5476B), dark: hex(0xE08AA8))
            }
        }

        private static func hex(_ value: UInt32) -> NSColor {
            NSColor(
                srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1)
        }

        static func severity(_ severity: Severity) -> Color {
            switch severity {
            case .critical: color(.severityCritical)
            case .warn: color(.severityWarn)
            case .info: color(.severityInfo)
            }
        }

        /// One dynamic colour per role. It reads the theme each time it resolves:
        /// Paper from the tested `PaletteSpec`, macOS from the system's own colours,
        /// which already follow the accent colour and "Increase contrast".
        static func color(_ role: PaletteRole) -> Color {
            let spec = PaletteSpec.paper
            guard let light = spec.light[role], let dark = spec.dark[role] else { return .clear }
            let name = PaletteSpec.macOSRoles[role]
            let tinted = PaletteSpec.macOSTintedTextRoles.contains(role)
            return Color(nsColor: NSColor(name: nil) { appearance in
                if ThemeStore.current == .macOS, let name {
                    // A system hue as text keeps its hue but not always its
                    // lightness: yellow on a white window read at 1.4:1.
                    return tinted
                        ? nsColor(readableSystem(name, in: appearance))
                        : ThemeStore.nsColor(name)
                }
                return nsColor(isDark(appearance) ? dark : light)
            })
        }

        /// The system colour `name` in `appearance`, moved just enough to read at
        /// 4.5:1 on both the window and the control background.
        private static func readableSystem(_ name: SystemColorName, in appearance: NSAppearance) -> RGBA {
            var result = RGBA(red: 0, green: 0, blue: 0)
            appearance.performAsCurrentDrawingAppearance {
                let colour = rgba(ThemeStore.nsColor(name))
                let grounds = [NSColor.windowBackgroundColor, .controlBackgroundColor].map(rgba)
                result = PaletteSpec.readable(colour, on: grounds)
            }
            return result
        }

        private static func rgba(_ colour: NSColor) -> RGBA {
            guard let srgb = colour.usingColorSpace(.sRGB) else { return RGBA(red: 0, green: 0, blue: 0) }
            return RGBA(
                red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
                blue: Double(srgb.blueComponent), alpha: Double(srgb.alphaComponent))
        }

        private static func isDark(_ appearance: NSAppearance) -> Bool {
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }

        private static func paperPage(_ appearance: NSAppearance) -> RGBA {
            let spec = PaletteSpec.paper
            let page = isDark(appearance) ? spec.dark[.paper] : spec.light[.paper]
            return page ?? RGBA(hex: 0xFAF7F2)
        }

        private static func nsColor(_ value: RGBA) -> NSColor {
            NSColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: value.alpha)
        }

        static func dynamic(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                isDark(appearance) ? dark : light
            })
        }
    }

    enum Typography {
        /// A named text role at the reader's chosen text size. Serif roles use New
        /// York, the system serif, so headings keep the paper voice; code uses SF Mono.
        static func font(_ style: TextStyle, weight: Font.Weight? = nil) -> Font {
            .system(
                size: style.baseSize * TextSize.current.factor,
                weight: weight ?? style.weight,
                design: ThemeStore.current == .macOS && style.design == .serif ? .default : style.design)
        }
    }

    /// An 8 pt grid, so every gap in the app is one of these.
    enum Metrics {
        static var panelWidth: CGFloat {
            switch TextSize.current {
            case .standard: 340
            case .large: 380
            case .larger: 420
            }
        }

        /// A fixed column width grown with the text size; a floor, never a clip.
        static func scaled(_ base: CGFloat) -> CGFloat {
            base * TextSize.current.factor
        }

        /// The Sessions screen's three columns at their narrowest. They grow with
        /// the text size like every other fixed width: at "Larger" German the
        /// fixed 200 + 400 + 340 clipped labels and broke words in the middle.
        static var sidebarMinWidth: CGFloat {
            scaled(200)
        }

        static var streamMinWidth: CGFloat {
            scaled(400)
        }

        static var detailMinWidth: CGFloat {
            scaled(340)
        }

        /// The main window's narrowest: the three columns, the dividers and a
        /// little air (960 at the standard size), but never wider than the
        /// screen it is on, so a large text size on a small display still opens.
        static var windowMinWidth: CGFloat {
            let columns = sidebarMinWidth + streamMinWidth + detailMinWidth + 20
            guard let screen = NSScreen.main?.visibleFrame.width, screen > 0 else { return columns }
            return min(columns, screen)
        }

        static let gutter: CGFloat = 14
        static let gap: CGFloat = 8
        static let radius: CGFloat = 10
        static let hairline: CGFloat = 1
    }
}

/// A one pixel rule in the ink colour, the only separator the panel uses.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Tokens.Palette.hairline)
            .frame(height: Tokens.Metrics.hairline)
    }
}

/// Small uppercase section label.
struct SectionLabel: View {
    let text: String
    var trailing: String?
    var centered = false

    init(text: String, trailing: String? = nil, centered: Bool = false) {
        self.text = text
        self.trailing = trailing
        self.centered = centered
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if centered {
                Spacer(minLength: 0)
            }
            Text(LocalizationStore.current.uppercased(text))
                .font(Tokens.Typography.font(.label))
                .kerning(0.7)
                .foregroundStyle(Tokens.Palette.secondary)
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(Tokens.Typography.font(.codeSmall))
                    .foregroundStyle(Tokens.Palette.tertiary)
            }
        }
    }
}
