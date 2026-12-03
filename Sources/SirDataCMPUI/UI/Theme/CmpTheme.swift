import SwiftUI
import SirDataCMP

/// Theme ViewModifier that reads CMP config colors and applies them.
/// (Optional `Theme?`: the Kotlin data class has no no-arg init exported
/// to Swift, so callers pass the config theme or nil for defaults.)
struct CmpTheme: ViewModifier {
    let theme: Theme?
    @Environment(\.colorScheme) var colorScheme

    func body(content: Content) -> some View {
        let resolved = ResolvedTheme(theme: theme, colorScheme: colorScheme)
        return content
            .cmpTint(resolved.main)
            // Publish the resolved theme so every nested component reads the
            // same colors / radius / text scale (mirrors Android's
            // CompositionLocalProvider in CmpTheme.kt).
            .environment(\.cmpResolvedTheme, resolved)
            // FRONT-1363 — the publisher's text size (`theme.textSize`). Applied
            // here, at the one place every screen goes through, by shifting the
            // user's Dynamic Type size one step instead of replacing it: 117 of
            // the 119 fonts of the package are semantic and must keep following
            // the system accessibility setting.
            .modifier(CmpTextSizeShift(step: resolved.textSizeStep))
    }
}

/// Shifts the inherited Dynamic Type size by `step` (-1 small, 0 medium, +1 big).
///
/// `DynamicTypeSize` is iOS 15+, the package minimum on every channel (podspecs
/// and `Package.swift`) — so no availability guard.
struct CmpTextSizeShift: ViewModifier {
    let step: Int
    /// The size inherited from above this modifier — the user's own setting.
    @Environment(\.dynamicTypeSize) private var inherited

    func body(content: Content) -> some View {
        content.dynamicTypeSize(step == 0 ? inherited : inherited.cmpShifted(by: step))
    }
}

extension DynamicTypeSize {
    /// The whole scale, built once rather than on every render.
    private static let cmpScale = Array(DynamicTypeSize.allCases)

    /// The size `step` notches away, clamped to the ends of the scale.
    func cmpShifted(by step: Int) -> DynamicTypeSize {
        let all = DynamicTypeSize.cmpScale
        guard let index = all.firstIndex(of: self) else { return self }
        return all[Swift.min(Swift.max(index + step, 0), all.count - 1)]
    }
}

extension View {
    func cmpTheme(_ theme: Theme?) -> some View {
        modifier(CmpTheme(theme: theme))
    }
}

// MARK: - Environment plumbing

private struct CmpResolvedThemeKey: EnvironmentKey {
    // Default value used before the config loads (and in previews).
    static let defaultValue = ResolvedTheme(theme: nil, colorScheme: .light)
}

extension EnvironmentValues {
    var cmpResolvedTheme: ResolvedTheme {
        get { self[CmpResolvedThemeKey.self] }
        set { self[CmpResolvedThemeKey.self] = newValue }
    }
}

private struct CmpFrameTextColorKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    /// FRONT-1525, revision 2 — the ONE colour of every text, chevron and icon of the greyed frame
    /// that contains a view (`ResolvedTheme.frameText`), or nil outside a frame. Mirror of Android's
    /// `LocalFrameTextColor`; toggles never read it, they keep the theme colours.
    var cmpFrameTextColor: Color? {
        get { self[CmpFrameTextColorKey.self] }
        set { self[CmpFrameTextColorKey.self] = newValue }
    }
}

// MARK: - Resolved theme

/// Swift mirror of Android's `SirDataColors` + `CmpTheme` composition locals.
///
/// Resolves the CMP config `Theme` (lightMode/darkMode hex strings + enums)
/// into SwiftUI values once, so every screen and component reads consistent
/// colors, corner radius, text scaling and layout flags. When no config is
/// loaded (`theme == nil`) it falls back to the built-in defaults, matching
/// the Kotlin `Theme()`/`ThemeMode()` defaults.
struct ResolvedTheme {
    // Colors
    let background: Color
    let main: Color
    /// Foreground color that contrasts with `main` (button label color).
    let onMain: Color
    let title: Color
    let text: Color
    let border: Color
    let overlay: Color
    /// FRONT-1525 — the DIMMED text colors of the purposes screen, at 4.5:1 at least on
    /// `background` (RGAA 3.2): the row name (`text`), its description and partner counts (`text`
    /// at 70 %) and its examples link (`main`). See `dimmed(_:opacity:over:)`.
    let dimmedText: Color
    let dimmedSecondaryText: Color
    let dimmedMain: Color
    /// FRONT-1525, revision 2 — the greyed frame of the purposes screens: its background, at about
    /// 1.15:1 from `background` toward `title`, and the ONE colour of every text inside it, at 4.5:1
    /// at least on it. nil when it cannot be computed: the screen then keeps the per-row dimming.
    /// See `frame(background:title:text:)`.
    let frameBackground: Color?
    let frameText: Color?
    /// FRONT-1525, revision 3 — the neutral outline of the "access to the device" block under A1, at
    /// about 1.6:1 from `background` toward `title`, like the frame background but further. nil when it
    /// cannot be computed: no outline. See `outline(background:title:)`.
    let frameOutline: Color?

    // Layout / typography
    let cornerRadius: CGFloat
    /// Publisher text size as a Dynamic Type shift: -1 small, 0 medium, +1 big
    /// (FRONT-1363). One notch is ~6-12 % depending on the size, the closest
    /// iOS gets to the web's ±1 px on 13 px (~7.7 %) without fixed font sizes.
    let textSizeStep: Int
    let position: ThemePosition
    let whiteLabel: Bool
    let closeButton: Bool
    let overlayEnabled: Bool

    // No-consent / set-choices button configuration
    let noConsentButton: ThemeNoConsentButton
    let noConsentButtonStyle: ThemeNoConsentButtonStyle
    let setChoicesStyle: ThemeSetChoicesStyle

    // Raw resolved mode values (for logo / watermark data URIs)
    let logoRaw: String
    let watermarkRaw: String

    init(theme: Theme?, colorScheme: ColorScheme) {
        let isDark = colorScheme == .dark
        guard let theme else {
            // Built-in defaults — mirror Kotlin Theme()/ThemeMode() defaults.
            background = Color(hex: "#FFFFFF", fallback: Color(.systemBackground))
            main = Color(hex: "#2563EB", fallback: .blue)
            onMain = .white
            title = Color(hex: "#111827", fallback: .primary)
            text = Color(hex: "#374151", fallback: .secondary)
            border = Color(hex: "#E5E7EB", fallback: Color(.separator))
            overlay = Color.black.opacity(0.5)
            cornerRadius = 12 // Kotlin Theme() default = ThemeBorderRadius.AVERAGE
            textSizeStep = 0
            position = .bottom
            whiteLabel = false
            closeButton = false
            overlayEnabled = false
            noConsentButton = .reject
            noConsentButtonStyle = .buttonBigDefault
            setChoicesStyle = .button
            logoRaw = ""
            watermarkRaw = ""
            dimmedText = ResolvedTheme.dimmed(text, over: background)
            dimmedSecondaryText = ResolvedTheme.dimmed(text, opacity: ResolvedTheme.secondaryTextOpacity, over: background)
            dimmedMain = ResolvedTheme.dimmed(main, over: background)
            let defaultFrame = ResolvedTheme.frame(background: background, title: title, text: text)
            frameBackground = defaultFrame?.background
            frameText = defaultFrame?.text
            frameOutline = ResolvedTheme.outline(background: background, title: title)
            return
        }

        let mode = ResolvedTheme.resolveMode(theme, isDark: isDark)
        background = Color(hex: mode.backgroundColor, fallback: Color(.systemBackground))
        let mainColor = Color(hex: mode.mainColor, fallback: .blue)
        main = mainColor
        onMain = ResolvedTheme.contrastOn(mainColor)
        title = Color(hex: mode.titleColor, fallback: .primary)
        text = Color(hex: mode.textColor, fallback: .secondary)
        border = Color(hex: mode.borderColor, fallback: Color(.separator))
        overlay = Color(hex: mode.overlayColor, fallback: Color.black.opacity(0.5))
        // Images : la règle du web, portée par `Utils.resolveTheme` (symbole déjà dans le binaire).
        // `NONE` vaut « aucune image », et une image vide du mode sombre reprend celle du mode
        // clair. Lire `mode.watermark` brut affichait le mot `NONE` en filigrane avec 1020/hmDnl
        // en mode sombre. Les couleurs, elles, restent choisies par `resolveMode` ci-dessus.
        let images = Utils.shared.resolveTheme(theme: theme)
        let imageMode = isDark ? images.darkMode : images.lightMode
        logoRaw = imageMode.logo
        watermarkRaw = imageMode.watermark

        // Kotlin enums export as classes — compare with `==` on case instances.
        // Scale = web's borderRadiusMap (App.jsx:60-65), the CSS `--border-radius`
        // every other radius derives from: containers take it as-is, buttons take
        // half of it (buttons.less `.btnContent`).
        let radius = theme.borderRadius
        if radius == ThemeBorderRadius.none { cornerRadius = 0 }
        else if radius == ThemeBorderRadius.light { cornerRadius = 4 }
        else if radius == ThemeBorderRadius.strong { cornerRadius = 24 }
        else { cornerRadius = 12 } // average / default

        let size = theme.textSize
        if size == ThemeTextSize.small { textSizeStep = -1 }
        else if size == ThemeTextSize.big { textSizeStep = 1 }
        else { textSizeStep = 0 } // medium / default

        position = theme.position
        whiteLabel = theme.whiteLabel
        closeButton = theme.closeButton
        overlayEnabled = theme.overlay
        noConsentButton = theme.noConsentButton
        noConsentButtonStyle = theme.noConsentButtonStyle
        setChoicesStyle = theme.setChoicesStyle
        dimmedText = ResolvedTheme.dimmed(text, over: background)
        dimmedSecondaryText = ResolvedTheme.dimmed(text, opacity: ResolvedTheme.secondaryTextOpacity, over: background)
        dimmedMain = ResolvedTheme.dimmed(main, over: background)
        let themeFrame = ResolvedTheme.frame(background: background, title: title, text: text)
        frameBackground = themeFrame?.background
        frameText = themeFrame?.text
        frameOutline = ResolvedTheme.outline(background: background, title: title)
    }

    /// Decoded publisher logo (raster data URI) for the active mode, or nil.
    var logoImage: UIImage? { decodeDataUriImage(logoRaw) }

    /// Decoded watermark image (raster data URI) for the active mode, or nil.
    var watermarkImage: UIImage? { decodeDataUriImage(watermarkRaw) }

    // MARK: - Mode resolution (mirrors SirDataColors.resolveThemeMode)

    /// Picks light vs dark mode. The API sends `darkMode: {}` (all defaults)
    /// when no dark theme is configured; in that case we fall back to light
    /// mode rather than silently overriding the publisher branding — matching
    /// the Android/web CMP behavior. Since `ThemeMode()` cannot be constructed
    /// in Swift (no-arg init not exported), we detect "all defaults" by
    /// comparing the documented Kotlin default values.
    static func resolveMode(_ theme: Theme, isDark: Bool) -> ThemeMode {
        if !isDark { return theme.lightMode }
        let d = theme.darkMode
        let isDefault = d.backgroundColor == "#FFFFFF"
            && d.mainColor == "#2563EB"
            && d.titleColor == "#111827"
            && d.textColor == "#374151"
            && d.borderColor == "#E5E7EB"
            && d.overlayColor == "#00000080"
            && d.logo.isEmpty
            && d.watermark.isEmpty
        return isDefault ? theme.lightMode : d
    }

    // MARK: - FRONT-1525 : dimmed text, 4.5:1 at least (mirrors TextContrast.dimmedArgb)

    /// The opacity of the secondary texts of a row (description, partner counts).
    static let secondaryTextOpacity = 0.7

    /// The contrast the dimmed text aims at: the RGAA 3.2 threshold (4.5:1) plus a margin for the
    /// 8-bit rounding, which moves the ratio by less than 0.04 (`TextContrast.DIMMED_RATIO`).
    static let dimmedRatio = 4.6

    /// Swift mirror of `TextContrast.dimmedArgb` (Kotlin, `shared/.../util/TextContrast.kt`, tested
    /// there over the whole colour cube): `color` at `opacity`, composed on `background`, then mixed
    /// with the background in LINEAR light down to `dimmedRatio`, rounded to 8 bits per channel. A
    /// colour that does not reach that ratio is returned as drawn, unchanged: dimming it would take it
    /// under the threshold. The background is taken as opaque. Written in Swift because the Swift of
    /// the package never names a Kotlin symbol added in the same PR (FRONT-1274); keep the two in step.
    static func dimmed(_ color: Color, opacity: Double = 1, over background: Color) -> Color {
        let back = components(background)
        return opaque(dimmedRgb(composed(color, opacity: opacity, over: back), over: back))
    }

    // MARK: - FRONT-1525, revision 2 : the greyed frame (mirrors TextContrast.frame)

    /// The contrast between the frame and the window background (`TextContrast.FRAME_RATIO`).
    static let frameRatio = 1.15

    /// Swift mirror of `TextContrast.frame`: the background of the greyed frame and the ONE colour of
    /// every text inside it, or nil when the frame background cannot be computed (the screen then
    /// keeps the per-row dimming). Same inputs, same branches, same order as the Kotlin.
    static func frame(background: Color, title: Color, text: Color) -> (background: Color, text: Color)? {
        let back = components(background)
        guard let frameRgb = towardTitleRgb(back, title: composed(title, over: back), ratio: frameRatio) else { return nil }
        return (opaque(frameRgb), opaque(frameTextRgb(composed(text, over: frameRgb), frame: frameRgb)))
    }

    /// The contrast between the outline of the block under A1 and the window background
    /// (`TextContrast.OUTLINE_RATIO`, revision 3).
    static let outlineRatio = 1.6

    /// Swift mirror of `TextContrast.outlineArgb` (revision 3): the outline of the "access to the
    /// device" block under A1, computed like the frame background but down to `outlineRatio`; nil when
    /// the title is too close to the background: no outline.
    static func outline(background: Color, title: Color) -> Color? {
        let back = components(background)
        return towardTitleRgb(back, title: composed(title, over: back), ratio: outlineRatio).map(opaque)
    }

    /// Mirror of `TextContrast.towardTitle` (behind `frameBackgroundArgb` and `outlineArgb`): the
    /// background moved toward the title colour, in linear light, down to `ratio`; nil when the title is
    /// too close to the background.
    private static func towardTitleRgb(_ back: Rgb, title: Rgb, ratio: Double) -> Rgb? {
        let backLuminance = luminance(back)
        let titleLuminance = luminance(title)
        if contrast(titleLuminance, backLuminance) < ratio { return nil }
        let target = targetLuminance(from: backLuminance, toward: titleLuminance, ratio: ratio)
        let share = (target - backLuminance) / (titleLuminance - backLuminance)
        return rounded(mixed(back, title, share: share))
    }

    /// Mirror of `TextContrast.frameTextArgb`: the text at `dimmedRatio` from the frame — moved toward
    /// the frame when above it, away from it (to black on a light frame, to white on a dark one) when
    /// below; black or white themselves when they cannot reach `dimmedRatio` (one of them always
    /// reaches 4.58:1).
    private static func frameTextRgb(_ text: Rgb, frame: Rgb) -> Rgb {
        let textLuminance = luminance(text)
        let frameLuminance = luminance(frame)
        if contrast(textLuminance, frameLuminance) > dimmedRatio { return dimmedRgb(text, over: frame) }
        let black: Rgb = (0, 0, 0)
        let white: Rgb = (1, 1, 1)
        let extreme = contrast(luminance(black), frameLuminance) >= contrast(luminance(white), frameLuminance) ? black : white
        let extremeLuminance = luminance(extreme)
        if contrast(extremeLuminance, frameLuminance) <= dimmedRatio { return extreme }
        let target = targetLuminance(from: frameLuminance, toward: extremeLuminance, ratio: dimmedRatio)
        let share = (target - textLuminance) / (extremeLuminance - textLuminance)
        return rounded(mixed(text, extreme, share: share))
    }

    // MARK: - FRONT-1525 : WCAG 2.x arithmetic in linear light (mirrors TextContrast's private helpers)

    private typealias Rgb = (r: Double, g: Double, b: Double)

    /// The sRGB components of `color` at `opacity`, composed on `back` as the screen draws them.
    private static func composed(_ color: Color, opacity: Double = 1, over back: Rgb) -> Rgb {
        let c = color.rgbComponents()
        let alpha = c.a * opacity
        return (c.r * alpha + back.r * (1 - alpha), c.g * alpha + back.g * (1 - alpha), c.b * alpha + back.b * (1 - alpha))
    }

    /// The colour of an opaque background (its own opacity ignored, as in `TextContrast`).
    private static func components(_ color: Color) -> Rgb {
        let c = color.rgbComponents()
        return (c.r, c.g, c.b)
    }

    /// Mirror of the body of `TextContrast.dimmedArgb`, on colours already composed and opaque.
    private static func dimmedRgb(_ text: Rgb, over back: Rgb) -> Rgb {
        let textLuminance = luminance(text)
        let backLuminance = luminance(back)
        guard contrast(textLuminance, backLuminance) > dimmedRatio else { return rounded(text) }
        let target = targetLuminance(from: backLuminance, toward: textLuminance, ratio: dimmedRatio)
        let share = (target - textLuminance) / (backLuminance - textLuminance)
        return rounded(mixed(text, back, share: share))
    }

    private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    private static func encoded(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }

    private static func luminance(_ c: Rgb) -> Double {
        0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    private static func contrast(_ first: Double, _ second: Double) -> Double {
        (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// The luminance at `ratio` from `from`, on the side of `toward` (`TextContrast.targetLuminance`).
    private static func targetLuminance(from: Double, toward: Double, ratio: Double) -> Double {
        toward > from ? ratio * (from + 0.05) - 0.05 : (from + 0.05) / ratio - 0.05
    }

    /// `from` mixed with `to` for the share `share`, channel by channel, in linear light.
    private static func mixed(_ from: Rgb, _ to: Rgb, share: Double) -> Rgb {
        func mix(_ a: Double, _ b: Double) -> Double { encoded(linear(a) + share * (linear(b) - linear(a))) }
        return (mix(from.r, to.r), mix(from.g, to.g), mix(from.b, to.b))
    }

    /// Each channel rounded to 8 bits: the colour the screen draws (`Rgb.toArgb` in Kotlin).
    private static func rounded(_ c: Rgb) -> Rgb {
        func byte(_ x: Double) -> Double { (min(max(x, 0), 1) * 255).rounded() / 255 }
        return (byte(c.r), byte(c.g), byte(c.b))
    }

    private static func opaque(_ c: Rgb) -> Color {
        Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }

    // MARK: - WCAG contrast (mirrors SirDataColors.contrastOn)

    /// Returns white or black depending on which contrasts better with the
    /// given color, per WCAG 2.0 relative luminance.
    static func contrastOn(_ color: Color) -> Color {
        let comps = color.rgbComponents()
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let l = 0.2126 * linearize(comps.r) + 0.7152 * linearize(comps.g) + 0.0722 * linearize(comps.b)
        let whiteContrast = 1.05 / (l + 0.05)
        let blackContrast = (l + 0.05) / 0.05
        return whiteContrast > blackContrast ? .white : .black
    }
}

// MARK: - Data-URI logo decoding

/// Decodes a CMP config logo/watermark of the form
/// `url(data:image/png;base64,...)` into a UIImage. Mirrors Android's
/// DataUriDecoder.
///
/// Note: only raster formats (PNG/JPEG/WebP) are decoded. SVG payloads
/// (`data:image/svg+xml;...`) return nil — UIKit has no built-in SVG
/// rasterizer (Android uses AndroidSVG). Callers render nothing in that case,
/// matching the graceful-absence behavior of the Android components.
func decodeDataUriImage(_ raw: String?) -> UIImage? {
    guard let raw, !raw.isEmpty,
          raw.contains("data:image/"),
          let start = raw.range(of: "base64,")?.upperBound else { return nil }
    var b64 = String(raw[start...])
    b64 = b64.trimmingCharacters(in: CharacterSet(charactersIn: "\"' )"))
    guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }
    return UIImage(data: data)
}

// MARK: - Color helpers

extension Color {
    /// Hex color with explicit fallback when the config value is empty.
    init(hex: String, fallback: Color) {
        if hex.trimmingCharacters(in: .whitespaces).isEmpty {
            self = fallback
        } else {
            self.init(hex: hex)
        }
    }

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            // Kotlin hex strings are #AARRGGBB (alpha first), e.g. "#00000080".
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 122, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    /// Extracts sRGB components (0...1) for luminance math.
    func rgbComponents() -> (r: Double, g: Double, b: Double, a: Double) {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
    }
}

// MARK: - Toggle state constants (mirror ConsentSelector.TOGGLE_STATE_*)

enum ToggleState {
    static let on = "ON"
    static let off = "OFF"
    /// Mixed, with at least one consent granted beneath the row.
    static let partiallyAccepted = "PARTIALLY_ACCEPTED"
    /// Mixed, granting no consent at all.
    static let partiallyRejected = "PARTIALLY_REJECTED"

    /// True for either form of mixity — the two states that share the centred thumb.
    static func isPartial(_ state: String) -> Bool {
        state == partiallyAccepted || state == partiallyRejected
    }
}
// There is deliberately no `mixed` constant any more: `""` now means one thing
// only — "this channel does not exist" — as returned by the per-channel state
// queries (purposeConsentState, purposeLIState…), which the rows test with
// `isEmpty` to decide whether to draw a toggle at all.

// MARK: - Toggle state names (accessible value)

/// The four toggle states' localized names.
///
/// `aria-checked`'s mobile equivalents take free text, which is the only reason
/// the fourth state can be expressed for assistive technologies at all: on the
/// web both partial states report `aria-checked="mixed"` and the difference
/// lives in the accessible name (`title` in `Toggle.jsx`). Same here, through
/// `accessibilityValue`.
///
/// Published through the environment so the ~10 `ConsentToggle` call sites need
/// no extra argument. Defaults are English and only cover previews: the real
/// values come from `Localize`, itself falling back to `Localize.FALLBACK_TEXTS`.
struct ToggleStateNames {
    var rejected = "Rejected"
    var partiallyRejected = "Partially rejected"
    var partiallyAccepted = "Partially accepted"
    var accepted = "Accepted"

    func name(for state: String) -> String {
        switch state {
        case ToggleState.on: return accepted
        case ToggleState.off: return rejected
        case ToggleState.partiallyAccepted: return partiallyAccepted
        default: return partiallyRejected
        }
    }

    /// Reads the four texts from the CMP locales. Called once per structure
    /// rebuild (never per render), so it costs four bridged calls in total.
    static func localized(_ localize: Localize) -> ToggleStateNames {
        let defaults = ToggleStateNames()
        // A missing key resolves to an empty string; an empty accessible value
        // would be worse than English, so keep the default in that case.
        func text(_ key: String, or fallback: String) -> String {
            let value = localize.getText(key: key)
            return value.isEmpty ? fallback : value
        }
        // The two newest keys are named as literals, not through `LocaleKey`, and
        // this is the ONLY place that spells them out. `Package.swift` points SPM
        // and CocoaPods consumers at the checked-in `SirDataCMP.xcframework`,
        // which predates them (#185) and is regenerated only at release
        // (docs/RELEASING.md step 1). `LocaleKey.partiallyRejected` would break
        // every integrator with "type 'LocaleKey' has no member …" — a failure no
        // CI here can surface, since testflight.yml rebuilds the framework before
        // compiling. Values are exactly LocaleKey.PARTIALLY_{REJECTED,ACCEPTED}
        // .key; route both back through `LocaleKey` once the binary ships them.
        return ToggleStateNames(
            rejected: text(LocaleKey.rejected.key, or: defaults.rejected),
            partiallyRejected: text("partiallyRejected", or: defaults.partiallyRejected),
            partiallyAccepted: text("partiallyAccepted", or: defaults.partiallyAccepted),
            accepted: text(LocaleKey.accepted.key, or: defaults.accepted)
        )
    }
}

private struct CmpToggleStateNamesKey: EnvironmentKey {
    static let defaultValue = ToggleStateNames()
}

extension EnvironmentValues {
    var cmpToggleStateNames: ToggleStateNames {
        get { self[CmpToggleStateNamesKey.self] }
        set { self[CmpToggleStateNamesKey.self] = newValue }
    }
}
