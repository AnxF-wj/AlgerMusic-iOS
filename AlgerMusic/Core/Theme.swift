import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0B0812)
    static let bgDeep = Color(hex: 0x07050C)
    static let card = Color(hex: 0x171021)
    static let cardSoft = Color(hex: 0x1F1730)
    static let line = Color.white.opacity(0.08)
    static let text = Color.white
    static let sub = Color.white.opacity(0.58)
    static let faint = Color.white.opacity(0.34)
    static let accent = Color(hex: 0xA855F7)
    static let accent2 = Color(hex: 0xEC4899)
    static let accent3 = Color(hex: 0x6366F1)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xA855F7), Color(hex: 0xEC4899)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var pageGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x1A0F2E), Color(hex: 0x0B0812), Color(hex: 0x07050C)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    init(hexString: String, fallback: Color = Theme.card) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "#", with: "")
        if s.count == 6, let v = UInt32(s, radix: 16) {
            self = Color(hex: v)
        } else {
            self = fallback
        }
    }
}

// MARK: - 通用组件

struct CoverImage: View {
    let url: String?
    var size: CGFloat
    var radius: CGFloat = 12

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.cardSoft)
            if let s = url, let u = URL(string: s), !s.isEmpty {
                AsyncImage(url: u) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        ProgressView().tint(Theme.faint).scaleEffect(0.7)
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var placeholder: some View {
        Image(systemName: "music.note")
            .font(.system(size: size * 0.3, weight: .semibold))
            .foregroundColor(Theme.faint)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.accentGradient)
                    .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            )
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Theme.text)
                if let s = subtitle {
                    Text(s).font(.system(size: 12)).foregroundColor(Theme.faint)
                }
            }
            Spacer()
            if let action = action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text("更多").font(.system(size: 12))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Theme.faint)
                }
            }
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundColor(Theme.faint)
            Text(title).font(.system(size: 15, weight: .medium)).foregroundColor(Theme.sub)
            if let m = message {
                Text(m)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.faint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}

struct Toast: Equatable {
    var text: String
    var id = UUID()
}
