import Foundation

/// SysEx de l'ADI-2 DAC (device ID 0x71). Vérifié sur le matériel : canal 3 = Line Out, canal 6 = Phones, canal 9 = IEM, index 12 = volume en dixièmes de dB.
/// Référence : protocole MIDI publié par RME, https://www.rme-audio.de/downloads/adi2remote_midi_protocol.zip
enum ADI2 {
    static let lineOut = 3, phones = 6, iem = 9
    static let requestDump: [UInt8] = [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x03, 0x09, 0xF7]
    static let volumeRange = -1145...60
    private static let header: [UInt8] = [0xF0, 0x00, 0x20, 0x0D, 0x71]
    private static let volumeIndex = 12, muteIndex = 15, loudnessIndex = 20
    private static let eqEnableIndex = 2, eqPresetIndex = 28

    /// Bascule Line Out / casque, si le DAC est en mode « Toggle Ph/Line ». Côté casque, la prise branchée décide : IEM si elle l'est, sinon Phones.
    static let toggleOutput: [UInt8] = header + [0x02, 0x67, 0x70, 0x01, 0xF7]

    static func setVolume(channel: Int, tenths: Int) -> [UInt8] {
        set(volumeIndex, min(max(tenths, volumeRange.lowerBound), volumeRange.upperBound), channel)
    }

    static func setMute(channel: Int, on: Bool) -> [UInt8] { set(muteIndex, on ? 1 : 0, channel) }

    static func setLoudness(channel: Int, on: Bool) -> [UInt8] { set(loudnessIndex, on ? 1 : 0, channel) }

    /// L'EQ d'une sortie est à l'adresse suivante (4, 7, 10). Charger un preset ne l'active pas.
    static func setEQ(channel: Int, on: Bool) -> [UInt8] { set(eqEnableIndex, on ? 1 : 0, channel + 1) }

    /// 0 = Manual, n + 1 = preset n (vérifié : 20 charge le preset 19). 22 = Clear efface les bandes : jamais envoyé.
    static func setEQPreset(channel: Int, select: Int) -> [UInt8] { set(eqPresetIndex, min(max(select, 0), 21), channel + 1) }

    /// Demandes des presets 1 à 20, nom compris (réponse 0x05 numéro, nom).
    static let presetRequests: [[UInt8]] = (0..<20).map { header + [0x03, UInt8(0x0A + $0), 0xF7] }

    private static func set(_ index: Int, _ value: Int, _ channel: Int) -> [UInt8] {
        let bits = value & 0xFFF
        return header + [0x02, UInt8(channel << 3 | index >> 2), UInt8((index & 3) << 5 | bits >> 7), UInt8(bits & 0x7F), 0xF7]
    }

    /// Volumes contenus dans un message 0x01 : canal vers dixièmes de dB.
    static func volumes(in message: [UInt8]) -> [Int: Int] { values(volumeIndex, in: message) }

    /// Muets contenus dans un message 0x01 : canal vers muet.
    static func mutes(in message: [UInt8]) -> [Int: Bool] { values(muteIndex, in: message).mapValues { $0 == 1 } }

    static func loudness(in message: [UInt8]) -> [Int: Bool] { values(loudnessIndex, in: message).mapValues { $0 == 1 } }

    /// EQ activé, par canal de sortie (lu à l'adresse EQ du canal).
    static func eqEnabled(in message: [UInt8]) -> [Int: Bool] { values(eqEnableIndex, in: message, eq: true).mapValues { $0 == 1 } }

    /// Preset EQ choisi, par canal de sortie : 0 = Manual, 1 = Temp, n + 1 = preset n.
    static func eqPresets(in message: [UInt8]) -> [Int: Int] { values(eqPresetIndex, in: message, eq: true) }

    /// Nom d'un preset EQ (1 à 20) ; 0x21 à 0x29 sont les noms des Setups, ignorés.
    static func presetName(in message: [UInt8]) -> (number: Int, name: String)? {
        guard message.count > 7, message.starts(with: header), message[5] == 0x05, (1...20).contains(message[6]) else { return nil }
        let name = String(decoding: message[7...].prefix { $0 != 0 && $0 != 0xF7 }, as: UTF8.self)
        return (Int(message[6]), name.trimmingCharacters(in: .whitespaces))
    }

    /// Valeurs d'un index pour les canaux 3, 6, 9 ; avec `eq`, lues aux adresses EQ 4, 7, 10 mais rangées sous le canal de sortie.
    /// Les adresses 13 et 14 (données des presets) sont ignorées.
    private static func values(_ index: Int, in message: [UInt8], eq: Bool = false) -> [Int: Int] {
        guard message.count > 6, message.starts(with: header), message[5] == 0x01 else { return [:] }
        let shift = eq ? 1 : 0
        var found: [Int: Int] = [:]
        for offset in stride(from: 6, to: message.count - 3, by: 3) {
            let channel = (Int(message[offset] >> 3) & 0x0F) - shift
            guard [3, 6, 9].contains(channel) else { continue }
            guard Int(message[offset] & 7) << 2 | Int(message[offset + 1] >> 5) & 3 == index else { continue }
            let raw = Int(message[offset + 1] & 0x1F) << 7 | Int(message[offset + 2])
            found[channel] = raw > 2047 ? raw - 4096 : raw
        }
        return found
    }

    /// Canal actif d'après l'octet d'état (0x04 = Line Out, 0x05 = Phones, 0x06 = IEM, relevés sur le DAC).
    static func activeChannel(_ status: UInt8) -> Int? {
        switch status & 3 {
        case 0: lineOut
        case 1: phones
        case 2: iem
        default: nil
        }
    }

    /// Réglage « Mute Line » (paramètre d'appareil 1) ; 2 = « Toggle Ph/Line ».
    static func muteLineMode(in message: [UInt8]) -> Int? {
        guard message.count > 6, message.starts(with: header), message[5] == 0x01 else { return nil }
        for offset in stride(from: 6, to: message.count - 3, by: 3) where message[offset] == 0x60 && message[offset + 1] >> 4 == 1 { return Int(message[offset + 2]) }
        return nil
    }

    /// Octet d'état du message 0x07.
    static func statusByte(in message: [UInt8]) -> UInt8? {
        guard message.count > 6, message.starts(with: header), message[5] == 0x07 else { return nil }
        return message[6]
    }

    /// Sorties utilisables d'après le message d'état : Line Out toujours, Phones si bit 0 de l'octet 10, IEM si bit 6 (relevés en branchant les prises).
    static func plugged(in message: [UInt8]) -> Set<Int>? {
        guard message.count > 10, statusByte(in: message) != nil else { return nil }
        return Set([lineOut] + (message[10] & 0x01 != 0 ? [phones] : []) + (message[10] & 0x40 != 0 ? [iem] : []))
    }
}
