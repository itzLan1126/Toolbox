import SwiftUI

struct FeatureIcon: View {
    let feature: any Feature
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let color = appearsActive ? Color.accentColor : .secondary
        Image(systemName: feature.systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 24, height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.12)))
    }
}
