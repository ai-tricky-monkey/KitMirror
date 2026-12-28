import SwiftUI

struct Panel<Contents: View>: View {
    @ViewBuilder var contents: Contents
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { contents }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.075)))
    }
}
