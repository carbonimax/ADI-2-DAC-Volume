// Vérification du protocole, octets relevés sur l'ADI-2 DAC réel.
import Foundation

let dump: [UInt8] = [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x01,
                     0x1A, 0x60, 0x00, 0x1B, 0x1C, 0x6B, 0x1B, 0x60, 0x00, 0x33, 0x1B, 0x23, 0x4B, 0x1F, 0x1C, 0xF7]
precondition(ADI2.volumes(in: dump) == [3: -405, 6: -605, 9: -100])
precondition(ADI2.volumes(in: Array(dump.prefix(5)) + [0x05, 0x21, 0xF7]).isEmpty)
precondition(ADI2.setVolume(channel: 3, tenths: -405) == [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x02, 0x1B, 0x1C, 0x6B, 0xF7])
precondition(ADI2.setVolume(channel: 3, tenths: 9999) == ADI2.setVolume(channel: 3, tenths: 60))
precondition(ADI2.setVolume(channel: 3, tenths: -9999) == ADI2.setVolume(channel: 3, tenths: -1145))
precondition(ADI2.statusByte(in: [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x07, 0x04, 0x30, 0xF7]) == 0x04)
precondition(ADI2.statusByte(in: dump) == nil)
let state: (UInt8) -> [UInt8] = { [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x07, 0x05, 0x30, 0x7E, 0x04, $0, 0x00, 0x00, 0x01, 0xF7] }
precondition(ADI2.plugged(in: state(0x41)) == [3, 6, 9] && ADI2.plugged(in: state(0x40)) == [3, 9] && ADI2.plugged(in: state(0x01)) == [3, 6])
precondition(ADI2.plugged(in: dump) == nil)
precondition(ADI2.mutes(in: dump) == [3: false])
precondition(ADI2.setMute(channel: 3, on: true) == [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x02, 0x1B, 0x60, 0x01, 0xF7])
precondition(ADI2.setMute(channel: 6, on: false) == [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x02, 0x33, 0x60, 0x00, 0xF7])
precondition(ADI2.activeChannel(0x04) == 3 && ADI2.activeChannel(0x05) == 6 && ADI2.activeChannel(0x06) == 9 && ADI2.activeChannel(0x07) == nil)
precondition(ADI2.muteLineMode(in: Array(dump.prefix(5)) + [0x01, 0x60, 0x10, 0x02, 0x60, 0x20, 0x01, 0xF7]) == 2)
precondition(ADI2.muteLineMode(in: dump) == nil)
precondition(ADI2.setVolume(channel: 6, tenths: -605) == [0xF0, 0x00, 0x20, 0x0D, 0x71, 0x02, 0x33, 0x1B, 0x23, 0xF7])
// EQ, presets et Loudness : écritures vérifiées sur l'IEM du DAC réel (set(10, 28, 20) a chargé le preset 19).
let head = Array(dump.prefix(5))
precondition(ADI2.setEQPreset(channel: 9, select: 20) == head + [0x02, 0x57, 0x00, 0x14, 0xF7])
precondition(ADI2.setEQPreset(channel: 9, select: 22) == ADI2.setEQPreset(channel: 9, select: 21))
precondition(ADI2.setEQ(channel: 9, on: true) == head + [0x02, 0x50, 0x40, 0x01, 0xF7])
precondition(ADI2.setLoudness(channel: 9, on: true) == head + [0x02, 0x4D, 0x00, 0x01, 0xF7])
let settings = head + [0x01, 0x20, 0x40, 0x01, 0x27, 0x00, 0x14, 0x50, 0x40, 0x00, 0x4D, 0x00, 0x01, 0x68, 0x40, 0x01, 0xF7]
precondition(ADI2.eqEnabled(in: settings) == [3: true, 9: false] && ADI2.eqPresets(in: settings) == [3: 20])
precondition(ADI2.loudness(in: settings) == [9: true] && ADI2.volumes(in: settings).isEmpty)
let feelGood: [UInt8] = [0x20, 0x20, 0x20, 0x20, 0x46, 0x65, 0x65, 0x6C, 0x20, 0x47, 0x6F, 0x6F, 0x64, 0x00, 0x20, 0x00]
precondition(ADI2.presetName(in: head + [0x05, 0x01] + feelGood + [0xF7])! == (1, "Feel Good"))
precondition(ADI2.presetName(in: head + [0x05, 0x21] + feelGood + [0xF7]) == nil)
// Aller-retour sur toute la plage.
for tenths in stride(from: -1145, through: 60, by: 5) {
    let written = ADI2.setVolume(channel: 3, tenths: tenths)
    precondition(ADI2.volumes(in: Array(written.prefix(5)) + [0x01] + written[6...8] + [0xF7]) == [3: tenths])
}
// Traductions : chaque langue a exactement les clés NSLocalizedString de l'app, avec les mêmes formats (%@, %02X).
// Un .strings mal formé ne donne aucune erreur à l'exécution : l'app afficherait les clés anglaises.
let source = (try? String(contentsOfFile: "Sources/main.swift", encoding: .utf8)) ?? ""
let keys = Set(source.matches(of: #/NSLocalizedString\("([^"]*)"/#).map { String($0.1) })
let formats = { (text: String) in text.matches(of: #/%[0-9]*[@dX]/#).map { String($0.0) } }
let languages = ((try? FileManager.default.contentsOfDirectory(atPath: "Resources")) ?? []).filter { $0.hasSuffix(".lproj") }
precondition(keys.count > 10 && languages.count > 1)
for language in languages {
    let data = FileManager.default.contents(atPath: "Resources/\(language)/Localizable.strings") ?? Data()
    let strings = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: String] ?? [:]
    precondition(Set(strings.keys) == keys, "\(language) : clés différentes de celles de Sources/main.swift")
    for (key, value) in strings { precondition(formats(key) == formats(value), "\(language) : format de « \(key) »") }
}
print("protocole et traductions OK")
