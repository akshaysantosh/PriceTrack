import SwiftUI

/// Akshay's personal design system: calm, crafted, sage paper and tea green.
/// Light-mode only by design (the source system is `color-scheme: light`) — see PriceTrackApp.
/// Matches Stash's theme (text styles for Dynamic Type, spacing/radius scales, a darker muted
/// text colour); PriceTrack adds the chart colours and price fonts below.
///
/// Accent rule: tea green (accentFill) and its deep text form (accent) are for the one primary action on a screen, the selected state, and
/// links — not for decoration. Green (`accentSuccess`) means "cheapest".
extension Color {
    static let ink = Color(hex: "#1f2a22")
    static let bodyText = Color(hex: "#34423a")
    static let textSecondary = Color(hex: "#59675d")
    /// Metadata and hints. Darkened from the old #8f8b84 so small text stays readable on the page.
    static let textMuted = Color(hex: "#5f6e63")
    static let bgPage = Color(hex: "#f3f5ef")
    static let bgCard = Color(hex: "#ffffff")
    static let borderCard = Color(hex: "#dfe5d8")
    static let accent = Color(hex: "#3a6a3a")
    /// Tea green: the *fill* of the one primary action, the selected chip and the selected tab.
    /// It is light, so ink (`accentOn`) goes on top. `accent` above is the same green deepened
    /// for text, links and tints.
    static let accentFill = Color(hex: "#bcd9a8")
    static let accentOn = Color(hex: "#1f2a22")
    /// App-icon hues, softened, for colour blocks, tiles and charts (ink on top).
    static let hueMoss = Color(hex: "#8aa066")
    static let hueTangerine = Color(hex: "#d98660")
    static let hueLagoon = Color(hex: "#6f98b8")
    static let hueGrape = Color(hex: "#9a86a8")
    static let hueMarigold = Color(hex: "#eac46a")
    static let accentSuccess = Color(hex: "#2c7a6c")
    static let chipBg = Color(hex: "#e6eedd")
    static let chipText = Color(hex: "#3c4d36")
    static let chipAltBg = Color(hex: "#f6ead0")
    static let chipAltText = Color(hex: "#6a4e12")
    static let calloutInfoBg = Color(hex: "#e8f0f5")
    static let calloutInfoBorder = Color(hex: "#c3d6e3")
    static let calloutInfoText = Color(hex: "#2f5a7d")
    static let calloutWarnBg = Color(hex: "#fbf1d6")
    static let calloutWarnBorder = Color(hex: "#ecd99a")
    static let calloutWarnText = Color(hex: "#6a4e12")

    /// Chart-only extension colors (not part of the base token set), chosen to sit
    /// comfortably alongside the warm palette for stores that aren't accent/success.
    static let chartBlue = Color(hex: "#6f98b8")
    static let chartPurple = Color(hex: "#9a86a8")
    static let chartOlive = Color(hex: "#8aa066")
    static let chartGold = Color(hex: "#eac46a")
    static let chartMaroon = Color(hex: "#d98660")
}

/// Built on text styles so everything scales with Dynamic Type.
enum AppFont {
    static func detailTitle() -> Font { .title2.weight(.bold) }
    static func cardHeadline() -> Font { .headline.weight(.bold) }
    static func rowTitle() -> Font { .callout.weight(.semibold) }
    static func sectionLabel() -> Font { .caption.weight(.semibold) }
    static func button() -> Font { .callout.weight(.semibold) }
    static func chip() -> Font { .footnote.weight(.semibold) }
    static func body() -> Font { .subheadline }
    static func secondaryDetail() -> Font { .footnote }
    static func caption() -> Font { .caption }
    /// A unit price inside a row (the one highlighted number).
    static func price() -> Font { .callout.weight(.bold) }
    /// The big cheapest-price figure on a detail screen.
    static func heroPrice() -> Font { .largeTitle.weight(.bold) }
}

enum AppSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum AppRadius {
    static let thumb: CGFloat = 14
    static let button: CGFloat = 14
    static let card: CGFloat = 20
    static let banner: CGFloat = 14
}

enum AppMetrics {
    static let cardRadius = AppRadius.card
    static let cardPadding = AppSpacing.l
    static let cardSpacing = AppSpacing.l
}

/// Per-store accent color for charts. Neutral chip styling is used for the primary UI so brand
/// colors don't clash with the warm palette; this is only used where a series needs to be
/// visually distinguished, e.g. the price history chart.
extension Store {
    var chartColor: Color {
        switch self {
        case .aldi: return .accent
        case .coles: return .accentSuccess
        case .woolworths: return .chartBlue
        case .costco: return .chartPurple
        case .vegetableMarket: return .chartOlive
        case .meatMarket: return .chartMaroon
        case .asianStore: return .chartGold
        }
    }
}
