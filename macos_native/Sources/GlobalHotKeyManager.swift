import Cocoa
import Carbon

enum GlobalHotKeyAction: UInt32, CaseIterable {
    case toolCursor = 1
    case toolPen = 2
    case toolLine = 3
    case toolRect = 4
    case toolCircle = 5
    case toolEraser = 6
    case toolSpotlight = 7
    case toggleVisibility = 8
    case toggleDashed = 9
    case clearCanvas = 10
    case undo = 11
    case cycleBrushSize = 12
    case openSettings = 13
    case togglePanel = 14

    var title: String {
        switch self {
        case .toolCursor: return "Cursor (Interactuar)"
        case .toolPen: return "Lápiz (Trazo libre)"
        case .toolLine: return "Línea recta"
        case .toolRect: return "Rectángulo"
        case .toolCircle: return "Círculo"
        case .toolEraser: return "Borrador"
        case .toolSpotlight: return "Punto de enfoque (Spotlight)"
        case .toggleVisibility: return "Mostrar / Ocultar anotaciones"
        case .toggleDashed: return "Alternar línea sólida / punteada"
        case .clearCanvas: return "Limpiar pantalla"
        case .undo: return "Deshacer último trazo"
        case .cycleBrushSize: return "Cambiar grosor de pincel"
        case .openSettings: return "Abrir Ajustes y Licencia"
        case .togglePanel: return "Mostrar / Ocultar panel flotante"
        }
    }

    var defaultKeyCode: UInt32 {
        switch self {
        case .toolCursor: return UInt32(kVK_ANSI_1)
        case .toolPen: return UInt32(kVK_ANSI_2)
        case .toolLine: return UInt32(kVK_ANSI_3)
        case .toolRect: return UInt32(kVK_ANSI_4)
        case .toolCircle: return UInt32(kVK_ANSI_5)
        case .toolEraser: return UInt32(kVK_ANSI_6)
        case .toolSpotlight: return UInt32(kVK_ANSI_7)
        case .toggleVisibility: return UInt32(kVK_ANSI_V)
        case .toggleDashed: return UInt32(kVK_ANSI_D)
        case .clearCanvas: return UInt32(kVK_ANSI_C)
        case .undo: return UInt32(kVK_ANSI_Z)
        case .cycleBrushSize: return UInt32(kVK_ANSI_B)
        case .openSettings: return UInt32(kVK_ANSI_Comma)
        case .togglePanel: return UInt32(kVK_ANSI_H)
        }
    }

    var defaultModifiers: UInt32 {
        return UInt32(controlKey | optionKey)
    }

    var activeBinding: StoredHotKey {
        AppPreferences.shared.customHotKey(for: rawValue) ?? StoredHotKey(keyCode: defaultKeyCode, modifiers: defaultModifiers)
    }

    var shortcutDisplay: String {
        let b = activeBinding
        return HotKeyFormatting.displayString(keyCode: b.keyCode, carbonModifiers: b.modifiers)
    }
}

enum HotKeyFormatting {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mod: UInt32 = 0
        if flags.contains(.control) { mod |= UInt32(controlKey) }
        if flags.contains(.option) { mod |= UInt32(optionKey) }
        if flags.contains(.shift) { mod |= UInt32(shiftKey) }
        if flags.contains(.command) { mod |= UInt32(cmdKey) }
        return mod
    }

    static func displayString(keyCode: UInt32, carbonModifiers: UInt32) -> String {
        var s = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { s += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { s += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { s += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { s += "⌘" }
        s += keyName(for: keyCode)
        return s
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_Space: return "Space"
        case kVK_Return: return "↵"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "Esc"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "#\(keyCode)"
        }
    }
}

final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private let signature: OSType = 0x50454E53 // 'PENS'
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private(set) var isRegistered: Bool = false

    var onAction: ((GlobalHotKeyAction) -> Void)?

    private init() {}

    func registerAll() {
        unregisterAll()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, eventRef, userData) -> OSStatus in
                guard let eventRef = eventRef, let userData = userData else {
                    return OSStatus(eventNotHandledErr)
                }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return err }

                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if let action = GlobalHotKeyAction(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        manager.onAction?(action)
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )

        guard status == noErr else { return }

        for action in GlobalHotKeyAction.allCases {
            let binding = action.activeBinding
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
            let regStatus = RegisterEventHotKey(
                binding.keyCode,
                binding.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if regStatus == noErr, let ref = hotKeyRef {
                hotKeyRefs.append(ref)
            }
        }
        isRegistered = !hotKeyRefs.isEmpty
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        isRegistered = false
    }
}
