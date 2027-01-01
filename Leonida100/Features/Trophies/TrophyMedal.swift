import SwiftUI

extension TrophyState {
    var grade: Grade { Grade(trophy.grade) }
}

struct TrophyMedal: View {
    let state: TrophyState
    var isConcealed = false
    var size: CGFloat = 44

    var body: some View {
        Medal(grade: state.grade, isEarned: state.isEarned, size: size) {
            Image(systemName: isConcealed ? "questionmark" : "trophy.fill").font(.system(size: size * 0.43, weight: .semibold))
        }
    }
}
