import SwiftUI

enum BergerPalette {
    static let black = Color(red: 0, green: 0, blue: 0)
    static let card = Color(red: 17 / 255.0, green: 17 / 255.0, blue: 19 / 255.0)
    static let border = Color(red: 34 / 255.0, green: 34 / 255.0, blue: 38 / 255.0)
    static let amber = Color(red: 245 / 255.0, green: 158 / 255.0, blue: 11 / 255.0)
    static let cool = Color(red: 56 / 255.0, green: 189 / 255.0, blue: 248 / 255.0)
    static let warm = Color(red: 251 / 255.0, green: 113 / 255.0, blue: 133 / 255.0)
}

#if os(iOS)
extension View {
    @ViewBuilder
    func bergerFormStyle() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
                .background(BergerPalette.black)
                .listRowBackground(BergerPalette.card)
                .tint(BergerPalette.amber)
        } else {
            self.background(BergerPalette.black)
                .listRowBackground(BergerPalette.card)
                .tint(BergerPalette.amber)
        }
    }
}
#endif
