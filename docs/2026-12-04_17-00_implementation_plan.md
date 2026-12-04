# Plan de Implementación — penScreen Pro, Atajos Globales y Ajustes/Licencia

Fecha: `2026-12-04 17:00`

## Objetivo
Evolucionar la aplicación nativa macOS sin Metal (`macos_native/`) con:
1. **Funciones PRO con badge `PRO`** (activas actualmente en modo acceso anticipado, preparadas para restringirse por suscripción o compra permanente en una versión posterior).
2. **Atajos globales del sistema** para todas las funciones básicas mediante Carbon `RegisterEventHotKey` (sin Metal y sin requerir permisos de Accesibilidad).
3. **Ventana nativa de Ajustes y Licencia** para preferencias, referencia de atajos globales e inserción/validación de clave de suscripción o compra permanente.

## Arquitectura y Módulos

### 1. Gestión de Licencias y Preferencias (`macos_native/Sources/LicenseManager.swift`)
- `LicenseManager` persistido en `UserDefaults`:
  - Bandera `static let enforceProGate = false`: mientras sea `false`, todas las herramientas PRO funcionan libremente; cambiarla a `true` en una versión futura habilitará el bloqueo automático para usuarios sin licencia.
  - Soporte de planes: `.free`, `.subscription`, `.lifetime`.
  - Validación de formato de clave (`PENS-SUB-XXXX-XXXX-XXXX` para suscripción, `PENS-PRO-XXXX-XXXX-XXXX` / `PENS-LIFE-XXXX-XXXX-XXXX` para compra permanente) con estado claro en español y activación/desactivación persistente.
- `AppPreferences` persistido en `UserDefaults`:
  - `globalHotkeysEnabled` (`Bool`, default `true`)
  - `spotlightDimAlpha` (`CGFloat`, default `0.68`, rango `0.30...0.90`)
  - `laserFadeDuration` (`TimeInterval`, default `2.2`, rango `1.0...5.0`)
  - `saveScreenshotToDesktop` (`Bool`, default `true`)
  - `rememberToolbarPosition` (`Bool`, default `true`)

### 2. Atajos Globales (`macos_native/Sources/GlobalHotKeyManager.swift`)
- Implementación sobre `Carbon.HIToolbox` (`RegisterEventHotKey` / `UnregisterEventHotKey` / `InstallEventHandler`), compatible con `x86_64` y `arm64`, funcionando incluso cuando otra app tiene el foco.
- Atajos globales por defecto para funciones básicas (`⌃⌥` = `Control + Option`):
  - `⌃⌥1`: Cursor (Interact)
  - `⌃⌥2`: Lápiz
  - `⌃⌥3`: Línea
  - `⌃⌥4`: Rectángulo
  - `⌃⌥5`: Círculo
  - `⌃⌥6`: Borrador
  - `⌃⌥7`: Punto de enfoque (Spotlight)
  - `⌃⌥V`: Mostrar / Ocultar dibujos
  - `⌃⌥D`: Línea sólida / punteada
  - `⌃⌥C`: Limpiar pantalla
  - `⌃⌥Z`: Deshacer
  - `⌃⌥B`: Cambiar grosor de pincel
  - `⌃⌥,`: Abrir Ajustes

### 3. Funciones PRO en Modelo y Lienzo (`Models.swift`, `CanvasOverlayWindow.swift`)
- **Flecha (`arrow`) [PRO]:** trazo vectorial con cabeza de flecha triangular proporcional al grosor; soporta modo sólido/punteado y `Shift` para ángulos de 45°.
- **Resaltador (`highlighter`) [PRO]:** trazo ancho translúcido (`strokeWidth * 3.0`, `alpha = 0.36`) para remarcar texto/código sin ocultarlo.
- **Puntero láser / tinta efímera (`laser`) [PRO]:** trazos luminosos con halo que se desvanecen automáticamente durante `laserFadeDuration` segundos usando un `Timer` que se detiene al vaciarse (`0 %` CPU en reposo).
- **Sellos numerados (`stepStamp`) [PRO]:** cada clic coloca un círculo numerado consecutivo (`1, 2, 3...`), con contador sincronizado con deshacer y limpiar.
- **Pizarra instantánea (`BoardMode`: transparente / oscura / blanca) [PRO]:** fondo sólido instantáneo detrás de los trazos para explicar diagramas sin distracciones.
- **Captura rápida con anotaciones (`captureScreen`) [PRO]:** captura la pantalla actual con las anotaciones visibles (excluyendo la barra flotante), copia al portapapeles (`NSPasteboard`) y opcionalmente guarda PNG en `~/Desktop/penScreen-YYYYMMDD-HHmmss.png` mostrando un aviso flotante temporal (HUD Toast).
- **Spotlight Pro [PRO]:**
  - Clic en modo enfoque **fija/suelta** el foco en pantalla para poder dibujar dentro del área iluminada con cualquier herramienta.
  - `Option + Scroll` ajusta la intensidad del oscurecimiento en tiempo real.
  - Tecla `R` (o clic derecho en Spotlight) alterna entre forma circular y rectangular redondeada.
- **Modificador `Shift`:** restringe Línea/Flecha a ángulos de 45° y Rectángulo a cuadrado perfecto.

### 4. Barra Flotante Rediseñada de 2 Columnas (`ToolbarWindow.swift`)
- Panel oscuro translúcido compacto (`width: 108 pt`, altura colapsada `~564 pt`), apto para pantallas de `900 px` y `1080 px`.
- Mantiene el arrastre con anclaje exacto (`dragGrabOffset`, cero deriva).
- Sección **Básico** (herramientas actuales) + sección **PRO** con badge dorado `PRO` en la esquina superior derecha de cada botón Pro.
- Botón de **Ajustes (`gearshape`)** en la barra y bandeja de 7 colores en cuadrícula compacta de 2 filas.

### 5. Ventana de Ajustes y Licencia (`macos_native/Sources/SettingsWindow.swift`)
- Ventana nativa AppKit con 3 pestañas (`NSTabView`):
  1. **General:** preferencias persistentes (atajos globales, opacidad spotlight, duración láser, captura en Escritorio, recordar posición).
  2. **Atajos Globales:** tabla completa de atajos globales de funciones básicas y atajos de apoyo (`Shift`, `Esc`, `Option+Scroll`).
  3. **Licencia PRO:** estado actual (acceso anticipado habilitado / suscripción activa / compra permanente activa), selector de tipo de licencia, campo para pegar clave, botones *Activar* y *Quitar licencia*, validación con feedback inmediato y listado de ventajas PRO.

### 6. Compilación y Verificación (`macos_native/build_dmg.sh`, `macos_native/Release.entitlements`)
- Enlazar `-framework Cocoa -framework Carbon` manteniendo verificación estricta de **cero `Metal.framework` y cero llamadas `MTL*`**.
- Usar `macos_native/Release.entitlements` (sin App Sandbox restrictivo para que el guardado de capturas en Escritorio y eventos globales funcionen sin bloqueos en distribución directa `.dmg`).
- Generar `dist/penScreen-3-YYYY-MM-DD-HHMM.dmg` (`VERSION_SEQ = 3`), verificar `codesign`, `hdiutil verify`, arranque con `0 bytes` en `stderr`, captura visual de la nueva barra con badges `PRO` y de la ventana de Ajustes/Licencia.
