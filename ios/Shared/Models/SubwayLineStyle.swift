import SwiftUI

public enum MTAFont {
    /// Authentic NYC MTA signage typeface (built natively into iOS).
    public static func bold(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue-Bold", size: size)
    }

    public static func medium(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue-Medium", size: size)
    }

    public static func regular(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue", size: size)
    }
}

public enum MTASignPalette {
    /// Pure jet-black Vignelli enamel station plate.
    public static let enamelBlack = Color.black
    /// Subtle dark footer bar for interactive widget controls.
    public static let enamelFooter = Color(red: 0.055, green: 0.059, blue: 0.067)
    /// Crisp hairline divider between arrival rows.
    public static let divider = Color.white.opacity(0.14)
    /// Pill button fill on black enamel background.
    public static let pillFill = Color.white.opacity(0.14)
    /// Muted metadata / direction arrow tint.
    public static let mutedText = Color(white: 0.62)
    /// Highlight color for Due / <= 2 min approaching trains.
    public static let approachingGreen = Color(red: 0.290, green: 0.871, blue: 0.502)
}

public enum SubwayLineStyle {
    public static let allLines: [String] = [
        "1", "2", "3",
        "4", "5", "6",
        "7",
        "A", "C", "E",
        "B", "D", "F", "M",
        "G",
        "J", "Z",
        "L",
        "N", "Q", "R", "W",
        "S", "SIR"
    ]

    /// Official NYC MTA subway trunk line hex colors.
    public static func backgroundColor(for route: String) -> Color {
        switch route.uppercased() {
        case "1", "2", "3":
            return Color(red: 0.933, green: 0.208, blue: 0.180) // #EE352E
        case "4", "5", "6", "6X":
            return Color(red: 0.000, green: 0.576, blue: 0.235) // #00933C
        case "7", "7X":
            return Color(red: 0.725, green: 0.200, blue: 0.678) // #B933AD
        case "A", "C", "E":
            return Color(red: 0.000, green: 0.224, blue: 0.651) // #0039A6
        case "B", "D", "F", "FX", "M":
            return Color(red: 1.000, green: 0.388, blue: 0.098) // #FF6319
        case "G":
            return Color(red: 0.424, green: 0.745, blue: 0.271) // #6CBE45
        case "J", "Z":
            return Color(red: 0.600, green: 0.400, blue: 0.200) // #996633
        case "L":
            return Color(red: 0.655, green: 0.663, blue: 0.675) // #A7A9AC
        case "N", "Q", "R", "W":
            return Color(red: 0.988, green: 0.800, blue: 0.039) // #FCCC0A
        case "S", "GS", "FS", "H":
            return Color(red: 0.502, green: 0.506, blue: 0.514) // #808183
        case "SIR", "SI":
            return Color(red: 0.000, green: 0.224, blue: 0.651) // #0039A6
        default:
            return Color(red: 0.35, green: 0.35, blue: 0.38)
        }
    }

    public static func foregroundColor(for route: String) -> Color {
        switch route.uppercased() {
        case "N", "Q", "R", "W":
            return .black
        default:
            return .white
        }
    }
}
