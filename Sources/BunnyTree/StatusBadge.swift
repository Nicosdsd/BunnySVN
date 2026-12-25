import SVNCore
import SwiftUI

extension SVNFileStatusKind {
    var color: Color {
        switch self {
        case .modified: return .orange
        case .added: return .green
        case .deleted, .missing: return .red
        case .replaced: return .purple
        case .conflicted, .obstructed: return .pink
        case .unversioned: return .blue
        case .ignored: return .gray
        case .external: return .teal
        case .normal, .unknown: return .secondary
        }
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    init(status: SVNFileStatusKind) {
        self.text = status.badge
        self.color = status.color
    }

    init(action: String) {
        self.text = action
        switch action.uppercased() {
        case "A": self.color = .green
        case "M": self.color = .orange
        case "D": self.color = .red
        case "R": self.color = .purple
        default: self.color = .secondary
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .frame(width: 18, height: 18)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(color.opacity(0.35), lineWidth: 0.5)
            )
    }
}

struct VCSKindBadge: View {
    let kind: VCSKind

    private var color: Color {
        kind == .git ? .orange : .blue
    }

    var body: some View {
        Text(kind.badgeTitle)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 3.5))
            .overlay(
                RoundedRectangle(cornerRadius: 3.5)
                    .strokeBorder(color.opacity(0.3), lineWidth: 0.5)
            )
    }
}
