import SwiftUI

/// Avionics Precision Instrumentation color palette inspired by aerospace flight decks
/// and high-contrast laboratory oscilloscopes.
public enum AvionicsColors {
    /// Deep matte graphite canvas (`#08090C`) — avoids harsh OLED blue shift.
    public static let obsidianVoid = Color(hex: 0x08090C)
    /// Elevated bezel and card containers (`#12141A`).
    public static let instrumentPanel = Color(hex: 0x12141A)
    /// Recessed inset surface (`#0D0F14`).
    public static let recessedWell = Color(hex: 0x0D0F14)
    /// Structural borders and technical graticule lines (`#222634`).
    public static let bezelLine = Color(hex: 0x222634)
    /// Primary active state, signal telemetry, active notify (`#FF7A00`).
    public static let aviationAmber = Color(hex: 0xFF7A00)
    /// Connected state, CRC-valid packets, nominal telemetry (`#00FF85`).
    public static let phosphorGreen = Color(hex: 0x00FF85)
    /// L2CAP streaming, byte stream highlighting, MTU tags (`#00E5FF`).
    public static let cryoCyan = Color(hex: 0x00E5FF)
    /// Packet drops, checksum mismatch, connection timeout (`#FF334B`).
    public static let criticalRed = Color(hex: 0xFF334B)
    /// High-contrast alphanumeric gauge text (`#F0F4F8`).
    public static let readoutPrimary = Color(hex: 0xF0F4F8)
    /// Units, UUID labels, timestamp ticks (`#6E788C`).
    public static let readoutMuted = Color(hex: 0x6E788C)
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
