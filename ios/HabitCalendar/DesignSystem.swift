import SwiftUI

enum LifeTheme {
    static let background = adaptive(0xF1F5EF, 0x111A15)
    static let panel = adaptive(0xFCFDF9, 0x19271F)
    static let border = adaptive(0xD7E2D8, 0x354A3C)
    static let muted = adaptive(0x4E6356, 0xB2C6B7)
    static let tint = adaptive(0x245840, 0xA6D3B4)
    static let highlight = adaptive(0xE1EEE4, 0x233C2D)
    static let forest = color(0x204B36)
    static let onForest = color(0xF4F8F2)
    static let forestDetail = color(0xC1D9C8)
    static let forestTrack = color(0x52735C)
    static let purple = adaptive(0x604478, 0xDCC5F4)
    static let purpleSurface = adaptive(0xEEE5F5, 0x362B43)
    static let calendarBackground = color(0x111715)
    static let calendarPanel = color(0x1D2722)
    static let calendarLine = color(0x36453C)
    static let calendarToday = color(0xCBB1EC)
    static let calendarTodayFill = color(0x332A41)
    static let negative = adaptive(0xA63843, 0xFDA4AF)
    static let awayBackground = adaptive(0xDBEAFE, 0x1E3A5F)
    static let awayInk = adaptive(0x1D4ED8, 0xBFDBFE)
    static let awayBorder = adaptive(0x93C5FD, 0x60A5FA)
    static let starInk = adaptive(0x8A5700, 0xFFD074)
    static let ink = color(0x1A1D1E)

    static func color(_ hex: UInt32) -> Color {
        Color(uiColor: UIColor(hex: hex))
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

extension HabitColor {
    var fill: Color {
        switch self {
        case .teal: return LifeTheme.color(0x2DD4BF)
        case .coral: return LifeTheme.color(0xFF7D61)
        case .orange: return LifeTheme.color(0xFFB461)
        case .indigo: return LifeTheme.color(0x818CF8)
        case .rose: return LifeTheme.color(0xFB7185)
        }
    }
}

extension Habit {
    var symbol: String {
        switch self {
        case .workout: return "flame"
        case .read: return "book-open"
        case .drink: return "beer-bottle"
        case .smoke: return "cigarette"
        case .noSpend: return "wallet"
        }
    }
}

extension Font {
    static let lifeTitle = custom("PlusJakartaSans-ExtraBold", size: 42, relativeTo: .largeTitle)
    static let lifeHeading = custom("PlusJakartaSans-Bold", size: 19, relativeTo: .title3)
    static let lifeLabel = custom("PlusJakartaSans-Bold", size: 15, relativeTo: .body)
    static let lifeBody = custom("PlusJakartaSans-Regular", size: 15, relativeTo: .body)
    static let lifeCaption = custom("PlusJakartaSans-SemiBold", size: 12, relativeTo: .caption)
    static let lifeAccent = custom("Kalam-Regular", size: 16, relativeTo: .subheadline)

    static func lifeNumber(_ size: CGFloat, relativeTo style: Font.TextStyle = .subheadline) -> Font {
        custom("JetBrainsMonoRoman-Regular", size: size, relativeTo: style)
    }
}

struct LifeHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.lifeTitle)
                .tracking(-1)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.lifeBody)
                    .foregroundStyle(LifeTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HabitIcon: View {
    let habit: Habit
    let swatch: HabitColor

    var body: some View {
        Image(habit.symbol)
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 24)
            .foregroundStyle(LifeTheme.ink)
            .frame(width: 48, height: 48)
            .background(swatch.fill, in: RoundedRectangle(cornerRadius: 15))
            .accessibilityHidden(true)
    }
}

extension View {
    func lifeCard(radius: CGFloat = 18, fill: Color = LifeTheme.panel, border: Color = LifeTheme.border) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    func lifeListBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(LifeTheme.background)
    }
}
