# Plan de Implementación — penScreen Plus (Bloques Desplegables, Top 5, Ajustes Plus y Plan Freemium)

Fecha: `2026-12-04 18:02`

## Objetivo
Incorporar las funciones avanzadas de los 3 bloques (**Presentación**, **Anotación**, **Productividad**) más la sección rápida **Top 5 Destacadas** bajo el nivel **PLUS** (con badge `PLUS` violeta, accesibles por el momento y preparadas para el modelo freemium `Gratuita → PRO → PLUS`), organizadas en **secciones desplegables** para mantener la barra compacta y sin saturación visual, junto con sus controles dedicados en la ventana de Ajustes y Licencia.

## Arquitectura y Cambios por Módulo

### 1. Licencias Freemium (Gratuita / PRO / PLUS), Preferencias y Launch at Login (`LicenseManager.swift`)
- `LicensePlan`: `.free`, `.proSubscription`, `.proLifetime`, `.plusSubscription`, `.plusLifetime`.
- Banderas de transición freemium:
  - `LicenseManager.enforceProGate = false`
  - `LicenseManager.enforcePlusGate = false`
  - Métodos `canUseProFeatures` y `canUsePlusFeatures` (en el futuro, una licencia PLUS desbloquea tanto PRO como PLUS).
- Claves admitidas:
  - PRO: `PENS-SUB-XXXX-XXXX-XXXX` (suscripción) / `PENS-PRO-XXXX-XXXX-XXXX` o `PENS-LIFE-XXXX-XXXX-XXXX` (permanente).
  - PLUS: `PENS-PSUB-XXXX-XXXX-XXXX` (suscripción) / `PENS-PLUS-XXXX-XXXX-XXXX` (permanente).
- `AppPreferences` ampliado (`UserDefaults`):
  - `launchAtLogin` (gestiona `~/Library/LaunchAgents/com.example.epicPenClone.plist`)
  - `launchMinimizedToMenuBar`
  - `multiMonitorEnabled` (lienzos independientes por cada pantalla conectada)
  - `presenterCursorHalo`, `presenterClickRipples`, `presenterKeystrokeHUD`
  - `breakTimerMinutes` (default `5`), `breakTimerTitle` (`"Volvemos en"`)
  - `magnifierZoom` (`2.5×`), `magnifierRadius` (`130 pt`)
  - `textFontSize` (`22 pt`), `pixelateBlockSize` (`14 px`), `shapeFillOpacity` (`0.22`)
  - `customPaletteHex` (persiste colores personalizados capturados con el cuentagotas)
  - `customHotKeys` (diccionario de atajos globales personalizados por acción)

### 2. Grabador de Atajos Globales Personalizables (`GlobalHotKeyManager.swift`)
- Cada `GlobalHotKeyAction` lee su `(keyCode, modifiers)` personalizado desde `AppPreferences` con respaldo a los valores por defecto (`⌃⌥1`..`⌃⌥H`).
- Método `displayString(for:)` dinámico y método `resetToDefaults()`.

### 3. Modelo Extendido (`Models.swift`)
- Nuevos `DrawType` con categoría `.plus`:
  - `text`, `pixelate`, `selectMove`, `curvedArrow`, `magnifier`, `regionCapture`, `pixelRuler`, `eyedropper`.
- Estados Plus en `AppState`:
  - `isScreenFrozen` + `frozenImages: [CGDirectDisplayID: CGImage]`
  - `isShapeFilled` (relleno translúcido en rectángulo/círculo)
  - `isPresenterHUDEnabled` (halo + ondas de clic + HUD de teclas)
  - `isBreakTimerActive` + `breakTimerRemainingSeconds` + `isBreakTimerPaused`
  - `selectedElementIndex`, `activePaletteIndex`, `palette: [NSColor]` (editable por cuentagotas)
  - `canvasesByDisplay`: soporte de elementos por pantalla en modo multi-monitor simultáneo.

### 4. Lienzo Multi-Monitor y Renderizado Plus (`CanvasOverlayWindow.swift`)
- **Texto rápido:** `NSTextField` flotante inline sobre el punto clicado; `Enter` confirma como elemento vectorial con fondo tipo cápsula legible.
- **Censura / Pixelado:** captura del rectángulo exacto bajo la app y mosaicado por CoreGraphics puro (downscale + nearest-neighbor `.none`, cero Metal), persistente y compatible con Undo/Move/Screenshot.
- **Seleccionar / Mover:** detección de hit-test sobre cualquier figura/texto/sello/pixelado, marco de selección, arrastre en vivo y borrado con `Delete/Backspace`.
- **Flecha curva (`curvedArrow`) + Relleno translúcido:** curva cuadrática Bézier con punta alineada a la tangente; relleno translúcido opcional en rectángulo y círculo.
- **Congelar pantalla (`Freeze`):** captura instantánea bajo el lienzo mostrada como fondo fijo para anotar sobre menús/tooltips.
- **Lupa / Zoom en vivo (`Magnifier`):** lente circular ampliada `2×–5×` (ajustable con Scroll) siguiendo el cursor; clic fija la lupa para anotar encima.
- **Temporizador de pausa (`Break Timer`):** superposición limpia de cuenta regresiva con `+`/`-`/Scroll para ajustar minutos y `Espacio` para pausar.
- **Captura de región (`regionCapture`):** selección por arrastre con medidas en vivo; copia al portapapeles y guarda PNG en Escritorio.
- **Regla de píxeles (`pixelRuler`):** mide `W × H px`, distancia diagonal y ángulo con cotas vectoriales.
- **Cuentagotas (`eyedropper`):** lupa de color + código HEX en vivo; clic guarda el color en el slot activo de la paleta.
- **Efectos de presentación (`PresenterHUD`):** halo del puntero, ondas animadas en clic izq./der. y cápsula de teclas pulsadas.

### 5. Barra Flotante con Secciones Desplegables (`ToolbarWindow.swift`)
- Secciones colapsables tipo acordeón con chevron (`▸` / `▾`) y badges `PRO` (dorado) / `PLUS` (violeta):
  - **Básico** (siempre visible, compacto)
  - **PRO** (desplegable: Flecha, Resaltador, Láser, Sellos, Pizarra, Captura completa)
  - **PLUS · Top 5** (desplegable: Texto, Pixelado, Congelar, Lupa, Captura región, Efectos clic/teclas)
  - **PLUS · Presentación** (desplegable: Congelar, Lupa, Efectos clic/teclas, Temporizador)
  - **PLUS · Anotación** (desplegable: Texto, Pixelado, Mover objetos, Flecha curva, Relleno)
  - **PLUS · Productividad** (desplegable: Captura región, Multi-monitor, Regla px, Cuentagotas)
- Redimensiona suavemente manteniendo el borde superior anclado y dentro de la pantalla.

### 6. Ventana de Ajustes Ampliada (`SettingsWindow.swift`)
- 4 pestañas nativas AppKit:
  1. **General:** atajos globales, iniciar con macOS (`Launch at Login`), arrancar minimizada, multi-monitor simultáneo, captura en Escritorio, recordar posición, oscurecimiento Spotlight y duración Láser.
  2. **Plus:** controles dedicados para Efectos de presentación (halo, ondas, teclas), Temporizador (minutos y título), Lupa (zoom), Anotación (fuente de texto, bloque de pixelado, opacidad de relleno) y botón *Restaurar paleta predeterminada*.
  3. **Atajos Globales:** lista interactiva con **Shortcut Recorder** para personalizar cada atajo básico + botón *Restaurar predeterminados*.
  4. **Licencia (PRO / PLUS):** estado actual, selector de plan (**PRO Suscripción**, **PRO Permanente**, **PLUS Suscripción**, **PLUS Permanente**), campo de clave, activación/desactivación y comparativa de planes.

### 7. Compilación y Verificación (`dist/penScreen-6-...dmg`)
- Compilación universal `x86_64` + `arm64` con Xcode 16.2 (`Cocoa` + `Carbon`, cero `Metal.framework`, cero `MTL*`).
- Verificación en vivo en este iMac: `0 bytes` en `stderr`, captura de la barra desplegable (colapsada y desplegando secciones **PLUS**) y de la nueva pestaña **Plus** / **Licencia PRO & PLUS**.
