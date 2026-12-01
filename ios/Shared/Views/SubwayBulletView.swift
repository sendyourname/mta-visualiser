import SwiftUI

public struct SubwayBulletView: View {
    public let route: String
    public let isExpress: Bool
    public let size: CGFloat
    public let isSelected: Bool

    public init(
        route: String,
        isExpress: Bool = false,
        size: CGFloat = 24,
        isSelected: Bool = false
    ) {
        self.route = route
        self.isExpress = isExpress
        self.size = size
        self.isSelected = isSelected
    }

    private var labelFontSize: CGFloat {
        if route.count >= 3 {
            return size * 0.36
        }
        return size * (isExpress ? 0.52 : 0.60)
    }

    public var body: some View {
        ZStack {
            if isExpress {
                RoundedRectangle(cornerRadius: size * 0.12)
                    .fill(SubwayLineStyle.backgroundColor(for: route))
                    .frame(width: size * 0.74, height: size * 0.74)
                    .rotationEffect(.degrees(45))
            } else {
                Circle()
                    .fill(SubwayLineStyle.backgroundColor(for: route))
                    .frame(width: size, height: size)
            }

            Text(route)
                .font(MTAFont.bold(labelFontSize))
                .tracking(-0.3)
                .foregroundStyle(SubwayLineStyle.foregroundColor(for: route))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .overlay {
            if isSelected {
                Circle()
                    .strokeBorder(Color.white, lineWidth: 2)
                    .frame(width: size + 4, height: size + 4)
            }
        }
        .accessibilityLabel(isExpress ? "\(route) express train" : "\(route) train")
    }
}
