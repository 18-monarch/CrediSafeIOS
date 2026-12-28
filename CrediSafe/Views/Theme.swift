import SwiftUI

enum CrediSafeTheme {
    static let accent = Color(red: 0.18, green: 0.78, blue: 0.58)
    static let panel = Color(uiColor: .secondarySystemBackground)
}

struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(CrediSafeTheme.accent)
            Text(value).font(.system(size: 27, weight: .bold, design: .rounded)).minimumScaleFactor(0.7).lineLimit(1)
            Text(title).font(.subheadline.weight(.semibold))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(CrediSafeTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }
}
