import SwiftUI

enum LifeTheme {
    static let background = adaptive(0xF8FAFA, 0x111819)
    static let panel = adaptive(0xFFFFFF, 0x192325)
    static let border = adaptive(0xE8EEEE, 0x2C3A3D)
    static let muted = adaptive(0x53666B, 0xAFC2C4)
    static let tint = adaptive(0x0D6D63, 0x71E8D7)
    static let highlight = adaptive(0xF0FFFD, 0x173531)
    static let negative = adaptive(0xA63843, 0xFDA4AF)
    static let awayBackground = adaptive(0xF0EDFF, 0x2C2543)
    static let awayInk = adaptive(0x58458E, 0xD8CAFF)
    static let awayBorder = adaptive(0xB6A8EC, 0x8070B8)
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
        case .drink: return "droplet"
        case .smoke: return "cigarette"
        case .noSpend: return "wallet"
        }
    }
}

extension Font {
    static let lifeTitle = custom("PlusJakartaSans-ExtraBold", size: 46, relativeTo: .largeTitle)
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
            if let subtitle {
                Text(subtitle)
                    .font(.lifeAccent)
                    .foregroundStyle(LifeTheme.tint)
            }
            Text(title)
                .font(.lifeTitle)
                .tracking(-2)
                .accessibilityAddTraits(.isHeader)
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
    func lifeCard(radius: CGFloat = 28) -> some View {
        background(LifeTheme.panel, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(LifeTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    func lifeListBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(LifeTheme.background)
    }
}
