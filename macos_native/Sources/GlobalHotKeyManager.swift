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

    var shortcutDisplay: String {
        switch self {
        case .toolCursor: return "⌃⌥1"
        case .toolPen: return "⌃⌥2"
        case .toolLine: return "⌃⌥3"
        case .toolRect: return "⌃⌥4"
        case .toolCircle: return "⌃⌥5"
        case .toolEraser: return "⌃⌥6"
        case .toolSpotlight: return "⌃⌥7"
        case .toggleVisibility: return "⌃⌥V"
        case .toggleDashed: return "⌃⌥D"
        case .clearCanvas: return "⌃⌥C"
        case .undo: return "⌃⌥Z"
        case .cycleBrushSize: return "⌃⌥B"
        case .openSettings: return "⌃⌥,"
        case .togglePanel: return "⌃⌥H"
        }
    }

    var keyCode: UInt32 {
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

    var modifiers: UInt32 {
        return UInt32(controlKey | optionKey)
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
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
            let regStatus = RegisterEventHotKey(
                action.keyCode,
                action.modifiers,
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
