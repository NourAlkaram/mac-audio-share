/// Short code a device must present before it is sent any audio.
public enum PairingCode {
    /// No 0/O or 1/I/L, which are easily misread.
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    public static func random() -> String {
        String((0..<6).map { _ in alphabet.randomElement()! })
    }

    static func matches(_ given: String, _ expected: String) -> Bool {
        given.uppercased().filter { $0.isLetter || $0.isNumber } == expected
    }
}
