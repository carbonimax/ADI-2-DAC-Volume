import AppKit
import CoreAudio
import CoreMIDI
import os

private let log = Logger(subsystem: "com.millerbros.adi2volume", category: "app")

/// Barre de menus : volume de la sortie active de l'ADI-2 DAC piloté par les touches volume quand le DAC est la sortie par défaut.
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let info = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let infoSeparator = NSMenuItem.separator()
    private let header = NSMenuItem.sectionHeader(title: NSLocalizedString("Output", comment: "Menu section"))
    private let outputs = [("Line Out", ADI2.lineOut), ("Phones", ADI2.phones), ("IEM", ADI2.iem)].map { name, channel in
        let item = NSMenuItem(title: name, action: #selector(selectOutput(_:)), keyEquivalent: "")
        item.tag = channel
        return item
    }
    private let eqItem = NSMenuItem(title: NSLocalizedString("Parametric EQ", comment: ""), action: nil, keyEquivalent: "")
    /// Tag : -1 = EQ désactivé, sinon la valeur de choix du preset (0 = Manual, n + 1 = preset n).
    private let eqChoices = ([(NSLocalizedString("Off", comment: "EQ disabled"), -1), (NSLocalizedString("Manual", comment: "EQ manual settings"), 0)]
        + (1...20).map { ("Preset \($0)", $0 + 1) }).map { name, tag in
        let item = NSMenuItem(title: name, action: #selector(selectEQ(_:)), keyEquivalent: "")
        item.tag = tag
        return item
    }
    private let loudnessItem = NSMenuItem(title: "Loudness", action: #selector(toggleLoudness(_:)), keyEquivalent: "")
    private var client = MIDIClientRef(), inPort = MIDIPortRef(), outPort = MIDIPortRef()
    private var source = MIDIEndpointRef(), destination = MIDIEndpointRef()
    private var sysex: [UInt8] = []
    private var tap: CFMachPort?
    private var dacName: String?

    private var status: UInt8?
    private var volumes: [Int: Int] = [:]
    private var mutes: [Int: Bool] = [:]
    private var eqOn: [Int: Bool] = [:], eqSelect: [Int: Int] = [:], loudness: [Int: Bool] = [:]
    private var presetNames: [Int: String] = [:]
    private var pendingMute = false
    private var canToggle = false
    /// Changement de sortie en cours : sortie voulue, sortie de départ, sortie avant la dernière bascule.
    private var target: Int?, origin: Int?, from: Int?
    private var toggledAt = Date.distantPast
    private var plugged: Set<Int> = [ADI2.lineOut, ADI2.phones, ADI2.iem] // jusqu'au premier état du DAC
    private var pending = 0, lastChannel = 0
    private var requestedAt = Date.distantPast, lastWrite = Date.distantPast
    private var refresh: DispatchWorkItem?

    private var channel: Int? { status.flatMap(ADI2.activeChannel) }
    private var ready: Bool { destination != 0 && channel != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        info.isEnabled = false
        menu.addItem(info)
        menu.addItem(infoSeparator)
        menu.addItem(header)
        for output in outputs {
            output.target = self
            menu.addItem(output)
        }
        menu.addItem(.separator())
        let eqMenu = NSMenu()
        eqMenu.autoenablesItems = false
        for choice in eqChoices {
            choice.target = self
            eqMenu.addItem(choice)
            if choice.tag == 0 { eqMenu.addItem(.separator()) }
        }
        eqItem.submenu = eqMenu
        menu.addItem(eqItem)
        loudnessItem.target = self
        menu.addItem(loudnessItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: NSLocalizedString("Quit", comment: ""), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        item.menu = menu
        item.button?.image = NSImage(systemSymbolName: "hifispeaker", accessibilityDescription: NSLocalizedString("ADI-2 DAC volume", comment: ""))
        item.button?.imagePosition = .imageLeading

        MIDIClientCreateWithBlock("ADI-2 Volume" as CFString, &client) { [weak self] note in
            if note.pointee.messageID == .msgSetupChanged { DispatchQueue.main.async { self?.connect() } }
        }
        MIDIInputPortCreateWithBlock(client, "in" as CFString, &inPort) { [weak self] list, _ in
            let offset = MemoryLayout<MIDIPacket>.offset(of: \MIDIPacket.data)!
            var bytes: [UInt8] = []
            for packet in list.unsafeSequence() {
                let start = UnsafeRawPointer(packet).advanced(by: offset).assumingMemoryBound(to: UInt8.self)
                bytes += UnsafeBufferPointer(start: start, count: Int(packet.pointee.length))
            }
            DispatchQueue.main.async { self?.receive(bytes) }
        }
        MIDIOutputPortCreate(client, "out" as CFString, &outPort)

        var address = defaultOutput
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in self?.connect() }
        let allowed = CGRequestListenEventAccess()
        log.notice("autorisation écoute : \(allowed, privacy: .public)")
        connect()
        installTap()
    }

    // MARK: Détection du DAC

    private var defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private func defaultOutputName() -> String? {
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultOutput, 0, nil, &size, &device) == noErr else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    /// Le port MIDI porte le nom du périphérique audio, numéro de série compris : « ADI-2 DAC (12345678) Port 1 ».
    private func connect() {
        let name = defaultOutputName()
        dacName = name?.hasPrefix("ADI-2 DAC") == true ? name : nil
        let newSource = endpoint(count: MIDIGetNumberOfSources(), at: MIDIGetSource)
        destination = endpoint(count: MIDIGetNumberOfDestinations(), at: MIDIGetDestination)
        if newSource != source {
            if source != 0 { MIDIPortDisconnectSource(inPort, source) }
            source = newSource
            (status, volumes, mutes, pending, pendingMute, canToggle) = (nil, [:], [:], 0, false, false)
            target = nil
            (eqOn, eqSelect, loudness, presetNames) = ([:], [:], [:], [:])
            if source != 0 { MIDIPortConnectSource(inPort, source, nil); requestPresetNames() }
        }
        if destination != 0 { send(ADI2.requestDump) }
        updateUI()
    }

    private func endpoint(count: Int, at get: (Int) -> MIDIEndpointRef) -> MIDIEndpointRef {
        guard let dacName else { return 0 }
        return (0..<count).map(get).first { endpoint in
            var name: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
            return (name?.takeRetainedValue() as String?)?.hasPrefix(dacName) == true
        } ?? 0
    }

    /// Après la lecture complète, un preset à la fois, comme ADI-2 Remote.
    /// shortcut: noms lus à la connexion du DAC seulement ; un preset renommé dans ADI-2 Remote garde l'ancien nom jusqu'à la reconnexion.
    private func requestPresetNames() {
        for (number, request) in ADI2.presetRequests.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1 + 0.15 * Double(number)) { [weak self] in
                guard let self, self.destination != 0 else { return }
                self.send(request)
            }
        }
    }

    // MARK: MIDI

    private func send(_ message: [UInt8]) {
        var list = MIDIPacketList()
        let first = MIDIPacketListInit(&list)
        _ = MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, first, 0, message.count, message)
        MIDISend(outPort, destination, &list)
    }

    private func receive(_ bytes: [UInt8]) {
        for byte in bytes where byte < 0xF8 {
            if byte == 0xF0 { sysex = [] }
            sysex.append(byte)
            if byte == 0xF7 { handle(sysex); sysex = [] }
        }
    }

    private func handle(_ message: [UInt8]) {
        if let byte = ADI2.statusByte(in: message) {
            if byte != status {
                log.notice("état DAC 0x\(String(byte, radix: 16), privacy: .public)")
                (pending, pendingMute) = (0, false)
            }
            status = byte
            plugged = ADI2.plugged(in: message) ?? plugged
            if let goal = target { advance(toward: goal) }
            updateUI()
        }
        // 2 = Toggle Ph/Line, 3 = Toggle plugged (relevé sur le DAC)
        if let mode = ADI2.muteLineMode(in: message) { canToggle = [2, 3].contains(mode); updateUI() }
        if let preset = ADI2.presetName(in: message) { presetNames[preset.number] = preset.name; updateUI() }
        // Juste après une écriture, une réponse encore en route porte l'ancienne valeur.
        guard Date().timeIntervalSince(lastWrite) > 0.5 else { return }
        eqOn.merge(ADI2.eqEnabled(in: message)) { $1 }
        eqSelect.merge(ADI2.eqPresets(in: message)) { $1 }
        loudness.merge(ADI2.loudness(in: message)) { $1 }
        let received = ADI2.volumes(in: message)
        guard !received.isEmpty else { updateUI(); return }
        for (output, value) in received where volumes[output] != value {
            log.notice("volume lu canal \(output, privacy: .public) : \(value, privacy: .public)")
        }
        volumes.merge(received) { $1 }
        mutes.merge(ADI2.mutes(in: message)) { $1 }
        if let channel, let value = received[channel] {
            let (step, toggle) = (pending, pendingMute)
            (pending, pendingMute) = (0, false)
            if Date().timeIntervalSince(requestedAt) < 0.5 {
                if step != 0 { write(value + step) }
                if toggle, let muted = mutes[channel] { writeMute(!muted) }
            }
        }
        updateUI()
    }

    private func write(_ tenths: Int) {
        guard let channel else { return }
        if mutes[channel] == true { writeMute(false) } // comme macOS : sinon le volume monterait en silence
        let value = min(max(tenths, ADI2.volumeRange.lowerBound), ADI2.volumeRange.upperBound)
        log.notice("écriture canal \(channel, privacy: .public) : \(value, privacy: .public)")
        send(ADI2.setVolume(channel: channel, tenths: value))
        volumes[channel] = value
        wrote(channel)
    }

    private func writeMute(_ on: Bool) {
        guard let channel else { return }
        log.notice("muet canal \(channel, privacy: .public) : \(on, privacy: .public)")
        send(ADI2.setMute(channel: channel, on: on))
        mutes[channel] = on
        wrote(channel)
    }

    private func wrote(_ channel: Int) {
        lastChannel = channel
        lastWrite = Date()
        refresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.destination != 0 else { return }
            self.send(ADI2.requestDump)
        }
        refresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        updateUI()
    }

    private var inBurst: Bool { channel == lastChannel && Date().timeIntervalSince(lastWrite) < 1 }

    /// Le DAC ne signale pas les réglages faits ailleurs : on relit la valeur réelle avant chaque rafale de touches.
    private func requestFresh() {
        guard Date().timeIntervalSince(requestedAt) > 0.5 else { return }
        (pending, pendingMute) = (0, false)
        requestedAt = Date()
        send(ADI2.requestDump)
    }

    private func press(_ step: Int) {
        if inBurst, let channel, let volume = volumes[channel] { return write(volume + step) }
        requestFresh()
        pending += step
    }

    private func pressMute() {
        if inBurst, let channel, let muted = mutes[channel] { return writeMute(!muted) }
        requestFresh()
        pendingMute.toggle()
    }

    /// Le DAC n'a qu'une bascule, vers la sortie branchée suivante (Line Out, Phones, IEM en « Toggle plugged »).
    /// On bascule jusqu'à la sortie voulue, ou jusqu'au retour au départ si elle n'est pas joignable.
    @objc private func selectOutput(_ sender: NSMenuItem) {
        guard canToggle, ready, sender.tag != channel else { return }
        log.notice("bascule vers \(sender.title, privacy: .public)")
        (target, origin) = (sender.tag, channel)
        toggle()
    }

    private func toggle() {
        (from, toggledAt) = (channel, Date())
        send(ADI2.toggleOutput)
        (status, pending, pendingMute) = (nil, 0, false) // sortie inconnue jusqu'au prochain état du DAC
        updateUI()
    }

    private func advance(toward goal: Int) {
        // Un état encore inchangé peut précéder la bascule : on l'attend jusqu'à 2 s.
        guard let channel, channel != from || Date().timeIntervalSince(toggledAt) > 2 else { return }
        if channel == goal || channel == origin || channel == from {
            target = nil
        } else {
            toggle()
        }
    }

    // MARK: EQ et Loudness de la sortie active

    /// Un réglage changé dans ADI-2 Remote n'est pas signalé par le DAC : relu à chaque ouverture du menu.
    func menuWillOpen(_ menu: NSMenu) {
        if destination != 0 { send(ADI2.requestDump) }
    }

    @objc private func selectEQ(_ sender: NSMenuItem) {
        guard ready, let channel else { return }
        log.notice("EQ canal \(channel, privacy: .public) : \(sender.title, privacy: .public)")
        if sender.tag < 0 {
            send(ADI2.setEQ(channel: channel, on: false))
            eqOn[channel] = false
        } else {
            send(ADI2.setEQPreset(channel: channel, select: sender.tag))
            send(ADI2.setEQ(channel: channel, on: true)) // charger un preset n'active pas l'EQ
            (eqSelect[channel], eqOn[channel]) = (sender.tag, true)
        }
        wrote(channel)
    }

    @objc private func toggleLoudness(_ sender: NSMenuItem) {
        guard ready, let channel else { return }
        let on = loudness[channel] != true
        log.notice("loudness canal \(channel, privacy: .public) : \(on, privacy: .public)")
        send(ADI2.setLoudness(channel: channel, on: on))
        loudness[channel] = on
        wrote(channel)
    }

    // MARK: Touches volume

    private func installTap() {
        let callback: CGEventTapCallBack = { _, type, event, context in
            Unmanaged<App>.fromOpaque(context!).takeUnretainedValue().key(type, event)
            return Unmanaged.passUnretained(event)
        }
        // Niveau HID : une app comme Lunar avale ces touches au niveau session. Écoute seule : Surveillance de l'entrée suffit.
        let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
                                     eventsOfInterest: 1 << 14, callback: callback,
                                     userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let port { CGEvent.tapEnable(tap: port, enable: true) }
        // Sans autorisation, macOS crée le tap mais le laisse désactivé.
        if let port, CGEvent.tapIsEnabled(tap: port) {
            tap = port
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            log.notice("écoute installée")
        } else {
            if let port { CFMachPortInvalidate(port) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.installTap() }
        }
        updateUI()
    }

    private func key(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8 else { return }
        let code = ns.data1 >> 16 & 0xFFFF
        let isRepeat = ns.data1 & 1 == 1
        guard [0, 1, 7].contains(code) else { return } // NX_KEYTYPE_SOUND_UP, SOUND_DOWN, MUTE
        let keyState = ns.data1 >> 8 & 0xFF // 0x0A appui, 0x0B relâchement
        if keyState == 0x0B, code != 7, ready { return playFeedback(inverted: ns.modifierFlags.contains(.shift)) }
        guard keyState == 0x0A else { return }
        log.notice("touche volume reçue, prêt : \(self.ready, privacy: .public)")
        guard ready else { return }
        if code == 7 {
            if !isRepeat { pressMute() }
            return
        }
        let step = isRepeat ? 5 : 10 // 1 dB par appui, 0,5 dB en répétition
        press(code == 0 ? step : -step)
    }

    /// Son de macOS pour le volume ; absent, pas de bip.
    private let feedbackSound = NSSound(
        contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)

    /// Comme macOS : bip au relâchement d'une touche volume si « Émettre un son lorsque le volume est modifié » est activé (Réglages Système > Son),
    /// Maj inversant ce réglage, au volume des alertes. Joué sur la sortie par défaut, donc au nouveau volume du DAC.
    private func playFeedback(inverted: Bool) {
        let defaults = UserDefaults.standard
        guard (defaults.integer(forKey: "com.apple.sound.beep.feedback") == 1) != inverted, let sound = feedbackSound else { return }
        sound.volume = (defaults.object(forKey: "com.apple.sound.beep.volume") as? NSNumber)?.floatValue ?? 1
        sound.stop()
        sound.play()
    }

    private func updateUI() {
        let level = channel.flatMap { volumes[$0] }.map { String(format: "%.1f dB", locale: .current, Double($0) / 10) }
        let title = !ready ? "" : channel.flatMap { mutes[$0] } == true ? NSLocalizedString("Muted", comment: "Menu bar title") : level ?? ""
        if item.button?.title != title { item.button?.title = title } // chaque affectation redessine l'icône
        let state = dacName == nil ? NSLocalizedString("ADI-2 DAC is not the sound output", comment: "")
            : tap == nil ? NSLocalizedString("Input Monitoring permission required", comment: "macOS privacy setting")
            : destination == 0 ? NSLocalizedString("DAC MIDI port not found", comment: "")
            : status == nil ? NSLocalizedString("Waiting for the DAC", comment: "")
            : ready ? String(format: NSLocalizedString("%@ active: volume keys handled", comment: "Output name"), outputs.first { $0.tag == channel }?.title ?? "")
            : String(format: NSLocalizedString("Other output active (0x%02X): volume keys not handled", comment: ""), status!)
        if info.title != state { log.notice("\(state, privacy: .public), titre \(title, privacy: .public)") }
        info.title = state
        // Tout fonctionne : la ligne d'état n'apporte rien, seuls les problèmes s'affichent.
        let working = dacName != nil && tap != nil && ready
        info.isHidden = working
        infoSeparator.isHidden = working
        header.title = canToggle || !ready ? NSLocalizedString("Output", comment: "Menu section")
            : NSLocalizedString("Output (set Mute Line to “Toggle plugged” on the DAC)", comment: "")
        for output in outputs {
            output.state = output.tag == channel ? .on : .off
            output.isEnabled = canToggle && ready && plugged.contains(output.tag)
        }
        let eq = channel.flatMap { eqOn[$0] }, select = channel.flatMap { eqSelect[$0] }
        eqItem.isEnabled = ready && eq != nil
        for choice in eqChoices {
            if choice.tag > 1, let name = presetNames[choice.tag - 1], choice.title != name { choice.title = name }
            choice.state = (choice.tag < 0 ? eq == false : eq == true && choice.tag == select) ? .on : .off
        }
        let loud = channel.flatMap { loudness[$0] }
        loudnessItem.isEnabled = ready && loud != nil
        loudnessItem.state = loud == true ? .on : .off
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
