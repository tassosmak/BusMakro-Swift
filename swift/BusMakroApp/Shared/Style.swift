import SwiftUI
#if canImport(UIKit)
import UIKit
import TipKit
#endif

/// The Mac app's look, as SwiftUI: the same sizes, radii, fonts and colours (oasa/config.py, widgets.py).
enum Style {
    /// UI tests (-auditSolid): every glass background drawn solid, as with Reduce Transparency, so the
    /// contrast audit measures text against its card and not the map showing through the glass.
    static let auditSolid = ProcessInfo.processInfo.arguments.contains("-auditSolid")
    static let barHeight: CGFloat = 40        // PILL_H: search capsule and round buttons
    static let roundButton: CGFloat = 40      // FLOAT_BTN
    static let sheetRadius: CGFloat = 22
    /// The panel hugs the phone's rounded corners: its bottom corners are concentric with the
    /// screen's (about 47 pt on current iPhones) at the panel's inset from the edges.
    static let screenRadius: CGFloat = 47
    static let panelInset: CGFloat = 8
    static var panelShape: UnevenRoundedRectangle {
        let bottom = screenRadius - panelInset
        return UnevenRoundedRectangle(topLeadingRadius: sheetRadius, bottomLeadingRadius: bottom,
                                      bottomTrailingRadius: bottom, topTrailingRadius: sheetRadius, style: .continuous)
    }
    static let gap: CGFloat = 13              // SHEET_GAP: one inset for everything in the panel
    static let lineMenuHeight: CGFloat = 22   // LINE_MENU_H
    static let cardRadius: CGFloat = 14
    // The app's three other roundings (one each, so nothing rounds "almost the same"):
    static let badgeRadius: CGFloat = 8       // line badges, small signs and pins
    static let controlRadius: CGFloat = 12    // fields, buttons, pictures inside cards
    static let chipHeight: CGFloat = 26       // CHIP_H
    /// Favourite stops on the map, until you pick another colour in Settings (a warm pink).
    static let favouriteColor = "#E8467C"

    /// SF Pro Rounded with fixed-width digits, for times and distances.
    /// The departure board look is on (Debug → Feature Flags → Departure board look).
    static var board: Bool { Flags.on(.departureBoard) }

    /// Live minutes: condensed figures like a stop's countdown sign on the board look, else rounded.
    static func minutes(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        board ? .system(size: UIFontMetrics.default.scaledValue(for: size * 1.12), weight: weight).width(.condensed).monospacedDigit()
              : rounded(size, weight)
    }

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .scaled(size, weight, design: .rounded).monospacedDigit()
    }
}

/// Frosted pane on the glass: a faint fill and a hairline edge (card_base in widgets.py).
extension ShapeStyle where Self == Color {
    /// Second lines on cards: .secondary turned nearly invisible on the panel's glass in dark mode.
    static var subtle: Color { Color.primary.opacity(0.78) }  // 4.5:1 on the glass and the sheets' grey (0.62 failed the audit, 0.72 nearly)
    // (Increase Contrast: the system makes .primary itself stronger, and the cards and glass get solid edges)
}

struct CardBackground: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
    func body(content: Content) -> some View {
        if Style.board {
            // one step up from the ink, a hairline edge: no glass rim, no shadow
            content
                .background(Color.boardInkRaised, in: RoundedRectangle(cornerRadius: Style.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Style.cardRadius, style: .continuous).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.07), lineWidth: 0.5))
        } else if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), contrast != .increased, !solid, scheme == .light {
            // light mode: each row is a pane of clear glass itself, its rim catching the light
            // (not in dark mode: iOS 27 draws the glass's own rim bright white there, a frame round every row)
            let shape = RoundedRectangle(cornerRadius: Style.cardRadius, style: .continuous)
            let dark = scheme == .dark
            content
                .glassEffect(.clear.tint(.white.opacity(dark ? 0.05 : 0.18)), in: shape)
                // the rim: a hairline, bright along the top where the light falls, fading down the sides
                // (no shadow: with the glass's own edge it made the border thick and smudgy)
                .overlay(shape.strokeBorder(LinearGradient(colors: dark ? [.clear]  // dark mode: the glass's own edge is enough (a white frame stood out)
                                                                  : [.white.opacity(0.9), .white.opacity(0.1), .white.opacity(0.3)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
        } else if Flags.on(.liquidGlass), contrast != .increased, !solid {
            // Liquid Glass: the rows sit on the glass itself, like Find My: a faint sheen, no fill
            content
                .background(.white.opacity(scheme == .light ? 0.28 : 0.06), in: RoundedRectangle(cornerRadius: Style.cardRadius))
                // light mode: a brighter edge and a soft shadow, so each row stands out from the glass
                .overlay(RoundedRectangle(cornerRadius: Style.cardRadius).strokeBorder(.white.opacity(scheme == .light ? 0.85 : 0.10), lineWidth: scheme == .light ? 1 : 0.5))
                .shadow(color: .black.opacity(scheme == .light ? 0.07 : 0), radius: 6, y: 2)
        } else {
            content
                .background(.background.opacity(solid ? 1 : contrast == .increased ? 0.9 : 0.6), in: RoundedRectangle(cornerRadius: Style.cardRadius))  // halfway between the old glass (0.45) and solid (0.72)
                .overlay(RoundedRectangle(cornerRadius: Style.cardRadius)
                    .strokeBorder(.primary.opacity(contrast == .increased ? 0.45 : 0.10), lineWidth: contrast == .increased ? 1 : 0.5))
        }
    }
}

/// The panel's glass: a material (it animates smoothly while the panel resizes; Liquid Glass
/// flashed dark on every frame of the minimize animation).
struct PanelGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        if Style.board {
            // the departure board: solid dark ink with a hairline, no glass (the map stays out of the panel)
            content.background(Color.boardInk, in: shape).overlay(shape.stroke(.white.opacity(0.08), lineWidth: 0.5))
        } else if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), !solid {
            // a neutral base under the glass: the map's parks and sea tinted the whole panel green or blue
            // (light mode: only a faint grey: white at 45 % made the whole panel milky and bright)
            content.glassEffect(.regular.tint(scheme == .dark ? Color.black.opacity(0.3) : Color(white: 0.5).opacity(0.08)), in: shape)
        } else {
            material(content)
        }
    }

    private func material(_ content: Content) -> some View {
        // thick enough that the map behind doesn't wash out the text (ultra-thin failed the contrast
        // audit over busy streets); solid with Reduce Transparency, edged with Increase Contrast
        content
            .background(solid ? AnyShapeStyle(.background) : AnyShapeStyle(.regularMaterial), in: shape)  // regular: the glassier look; cards carry the contrast
            .overlay(shape.stroke(contrast == .increased ? AnyShapeStyle(.primary.opacity(0.5)) : AnyShapeStyle(.separator), lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

/// The app's glass (glass() in widgets.py): thin material, rounded, with a separator-coloured hairline.
struct Glass<S: Shape>: ViewModifier {
    let shape: S
    /// Lights up and gives under the finger (Liquid Glass); off for labels that aren't buttons.
    var interactive = true
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), !solid {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            material(content)
        }
    }

    private func material(_ content: Content) -> some View {
        content
            .background(solid ? AnyShapeStyle(.background.secondary) : AnyShapeStyle(.thinMaterial), in: shape)
            .overlay(shape.stroke(contrast == .increased ? AnyShapeStyle(.primary.opacity(0.5)) : AnyShapeStyle(.separator), lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
    func glass<S: Shape>(_ shape: S, interactive: Bool = true) -> some View { modifier(Glass(shape: shape, interactive: interactive)) }
    /// The big filled button (Continue): Liquid Glass's prominent style when that's on.
    @ViewBuilder func prominentButton() -> some View {
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass) {
            buttonStyle(.glassProminent).tint(.strongBlue)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).tint(.strongBlue)
        }
    }
    func panelGlass<S: Shape>(_ shape: S) -> some View { modifier(PanelGlass(shape: shape)) }
}

/// Glass shapes near each other that blend and morph together (Liquid Glass); a plain group otherwise.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: Content
    var body: some View {
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// A coloured badge or sign: a pane of tinted Liquid Glass when that's on, a flat colour otherwise.
struct TintedGlass: ViewModifier {
    let color: Color
    var radius: CGFloat = 8
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Reduce Transparency or Increase Contrast: the flat colour (its text contrast is the checked one)
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), !solid, contrast != .increased {
            content.glassEffect(.regular.tint(color.opacity(0.9)), in: shape)
        } else {
            content.background(color, in: shape)
        }
    }
}

/// A round glass button with an SF Symbol (float_button in widgets.py).
struct RoundButton: View {
    let symbol: String
    var help: LocalizedStringKey = ""
    /// Turns round and round (a refresh at work).
    var spinning = false
    let action: () -> Void
    @State private var turns = 0.0
    /// The live value for the spin loop (its completion saw a stale copy of `spinning`, always true,
    /// so the button span forever).
    @State private var active = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.scaled(15, .medium))
                .rotationEffect(.degrees(turns * 360))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Style.roundButton, height: Style.roundButton)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // the symbol must fit its circle (Large Content Viewer shows it big)
        .accessibilityShowsLargeContentViewer()
        .help(help)
        .accessibilityLabel(help)  // VoiceOver reads the name, not the symbol
        .onChange(of: spinning) { active = spinning; if spinning { spin() } }
    }

    /// One whole turn at a time, so it never stops half-way round.
    private func spin() {
        withAnimation(.linear(duration: 0.7)) { turns += 1 } completion: { if active { spin() } }
    }
}

/// A line number on a blue rounded badge.
struct LineBadge: View {
    let line: String
    var width: CGFloat = 58
    @Environment(\.accessibilityReduceTransparency) private var systemSolid
    /// Reduce Transparency, or the accessibility audit checking contrast on solid backgrounds
    private var solid: Bool { systemSolid || Style.auditSolid }
    @Environment(\.colorSchemeContrast) private var contrast
    static let blue = Color(red: 0.0, green: 0.36, blue: 0.85)  // white text at 5.3:1 (0.40/0.92 was 4.5:1 exactly and failed the audit by rounding)
    var body: some View {
        let text = Text(line)
            .font(.scaled(15, .bold, design: .rounded))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .frame(minWidth: width, minHeight: 28)  // grows with the text size (a fixed box cut "040" off)
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass), !solid, contrast != .increased {
            // a coloured pane of glass: blue for buses, yellow for trolleys (dark text on the yellow)
            let trolley = TripColors.isTrolley(line)
            text.foregroundStyle(trolley ? Color.black : .white)
                .glassEffect(.regular.tint((trolley ? Color(red: 0.98, green: 0.70, blue: 0.10) : Self.blue).opacity(0.9)),
                             in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
        } else {
            text.foregroundStyle(.white).background(Self.blue, in: RoundedRectangle(cornerRadius: Style.badgeRadius, style: .continuous))
        }
    }
}

/// Low Power Mode: the phone halves the frame rate and slows the CPU, so the decorative motion
/// (pulses, ripples, staggered rows, gliding buses) stutters. With it on, those stay still.
@Observable final class LowPower {
    static let shared = LowPower()
    private(set) var on = ProcessInfo.processInfo.isLowPowerModeEnabled
    private init() {
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.on = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }
}

extension Font {
    /// The app's type sizes, following the system text size (Dynamic Type): each size is the text
    /// style it equals at the default setting (13 = footnote, 17 = body…), so it grows and shrinks
    /// with Settings → Display & Brightness → Text Size; the in-between sizes scale like the nearest style.
    static func scaled(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let styles: [(CGFloat, Font.TextStyle)] = [(11, .caption2), (12, .caption), (13, .footnote), (15, .subheadline),
                                                   (16, .callout), (17, .body), (20, .title3), (22, .title2), (28, .title), (34, .largeTitle)]
        // always the text style itself (a size worked out once at launch didn't follow a later Text Size
        // change, and the audit counted it as fixed): in-between sizes take the nearest style
        let nearest = styles.min { abs($0.0 - size) < abs($1.0 - size) }!
        return .system(nearest.1, design: design, weight: weight)
    }
}

/// A tip's background: the system's own Liquid Glass when that's on, the thin material otherwise.
struct TipGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *), Flags.on(.liquidGlass) { content } else { content.tipBackground(.thinMaterial) }
    }
}

/// Green and orange for text: the system's are about 2:1 on a light panel (live times, timetable
/// times, "Leave in 4 min"), under the 3:1 even big bold text needs. In light mode, darker shades
/// (4.1–4.6:1 measured on the glass); in dark mode, the system colours (they're bright on dark).
extension Color {
    static var liveText: Color { Style.board ? boardAmber : liveGreen }
    static let liveGreen = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemGreen : UIColor(red: 0.106, green: 0.498, blue: 0.227, alpha: 1) })   // #1B7F3A
    /// The departure board look: the amber of the countdown signs at Athens stops (bright on the dark
    /// ink it lives on; a deep amber, 4.6:1, should it ever sit on light)
    static let boardAmber = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.69, blue: 0.13, alpha: 1) : UIColor(red: 0.60, green: 0.36, blue: 0.0, alpha: 1) })
    /// The board's ink: the panel, and the cards one step up (depth from steps and hairlines, no shadow)
    static let boardInk = Color(red: 0.067, green: 0.071, blue: 0.082)       // #111215
    static let boardInkRaised = Color(red: 0.106, green: 0.114, blue: 0.129) // #1B1D21
    /// Secondary text that passes 4.5:1 on white and on black (the system grey only nearly does).
    /// The tracked bus button's ink on its yellow: a dark amber (5:1 on the pale yellow, light and dark)
    static let trackText = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.86, blue: 0.40, alpha: 1) : UIColor(red: 0.45, green: 0.32, blue: 0.0, alpha: 1) })
    static let quietText = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.74, alpha: 1) : UIColor(white: 0.36, alpha: 1) })
    /// A blue with white text at 4.5:1 (the system blue is about 4:1).
    static let strongBlue = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.04, green: 0.42, blue: 0.95, alpha: 1) : UIColor(red: 0.0, green: 0.36, blue: 0.85, alpha: 1) })
    /// Red text that passes 4.5:1, on its own light-red tint too.
    static let strikeText = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemRed : UIColor(red: 0.70, green: 0.07, blue: 0.07, alpha: 1) })
    /// The notices count on its orange tint: darker than laterText, which nearly failed there.
    static let badgeOrange = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.58, green: 0.29, blue: 0.0, alpha: 1) })
    static let laterText = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.702, green: 0.361, blue: 0.0, alpha: 1) })  // #B35C00
}

/// The app's two quiet fills, instead of a different grey on every screen: behind chips, fields and
/// idle buttons (subtle), and behind the chosen or pressed one (strong).
extension ShapeStyle where Self == Color {
    static var subtleFill: Color { Color.primary.opacity(0.07) }
    static var strongFill: Color { Color.primary.opacity(0.12) }
}

