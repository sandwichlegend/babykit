import BabylogCore
import SwiftUI
import UIKit

struct BabyAvatarView: View {
    let avatar: BabyAvatar?
    let name: String
    let colorIndex: Int
    let size: CGFloat

    init(avatar: BabyAvatar?, name: String, colorIndex: Int, size: CGFloat) {
        self.avatar = avatar
        self.name = name
        self.colorIndex = colorIndex
        self.size = size
    }

    init(baby: Baby, size: CGFloat) {
        self.init(avatar: baby.avatar, name: baby.name, colorIndex: Self.colorIndex(of: baby.id), size: size)
    }

    static func colorIndex(of id: BabyID) -> Int {
        id.avatarColorIndex(paletteCount: AvatarColor.defaultPalette.count)
    }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shadowOpacity = colorScheme == .dark ? 0 : 1.0
        content
            .frame(width: size, height: size)
            .clipShape(Circle())
            .shadow(color: .black.opacity(0.18 * shadowOpacity), radius: 5, y: 2.5)
            .shadow(color: .black.opacity(0.1 * shadowOpacity), radius: 1, y: 0.5)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        let tint = Self.tint(for: AvatarColor.defaultPalette[colorIndex % AvatarColor.defaultPalette.count])
        switch avatar {
        case .photo(let jpeg):
            if let image = DecodedAvatarCache.image(for: jpeg) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay { Circle().strokeBorder(Self.photoHairline, lineWidth: 1) }
            } else {
                initials(tint)
            }
        case .emoji(let emoji, let color):
            ZStack {
                Circle().fill(color.map(Self.tint(for:))?.background ?? tint.background)
                Text(emoji)
                    .font(.system(size: size * 0.54))
                    .minimumScaleFactor(0.5)
            }
        case nil:
            initials(tint)
        }
    }

    private func initials(_ tint: Tint) -> some View {
        ZStack {
            Circle().fill(tint.background)
            Text(Baby.initials(of: name))
                .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                .foregroundStyle(tint.foreground)
                .minimumScaleFactor(0.5)
        }
    }

    static func tint(for color: AvatarColor) -> Tint {
        tints[color]!
    }

    private static let tints = Dictionary(uniqueKeysWithValues: AvatarColor.allCases.map { ($0, Tint($0)) })

    struct Tint {
        let background: Color
        let foreground: Color

        init(_ color: AvatarColor) {
            switch color {
            case .coral: self.init(hue: 0.0)
            case .peach: self.init(hue: 0.07)
            case .amber: self.init(hue: 0.13)
            case .sage: self.init(hue: 0.3)
            case .mint: self.init(hue: 0.45)
            case .sky: self.init(hue: 0.55)
            case .indigo: self.init(hue: 0.65)
            case .lavender: self.init(hue: 0.78)
            case .rose: self.init(hue: 0.9)
            case .neutral:
                self.init(
                    light: UIColor(white: 0.92, alpha: 1), dark: UIColor(white: 0.28, alpha: 1),
                    lightForeground: UIColor(white: 0.4, alpha: 1), darkForeground: UIColor(white: 0.9, alpha: 1)
                )
            }
        }

        private init(hue: Double) {
            self.init(
                light: UIColor(hue: hue, saturation: 0.22, brightness: 0.96, alpha: 1),
                dark: UIColor(hue: hue, saturation: 0.45, brightness: 0.36, alpha: 1),
                lightForeground: UIColor(hue: hue, saturation: 0.65, brightness: 0.48, alpha: 1),
                darkForeground: UIColor(hue: hue, saturation: 0.25, brightness: 0.95, alpha: 1)
            )
        }

        private init(light: UIColor, dark: UIColor, lightForeground: UIColor, darkForeground: UIColor) {
            background = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
            foreground = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkForeground : lightForeground })
        }
    }

    private static let photoHairline = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.22)
                : UIColor(white: 0, alpha: 0.14)
        })
}

@MainActor
private enum DecodedAvatarCache {
    static let images: NSCache<NSData, UIImage> = {
        let cache = NSCache<NSData, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(for jpeg: Data) -> UIImage? {
        let key = jpeg as NSData
        if let image = images.object(forKey: key) { return image }
        guard let image = UIImage(data: jpeg)?.preparingForDisplay() else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}
