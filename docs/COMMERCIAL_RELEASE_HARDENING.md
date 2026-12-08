# Guía de Endurecimiento para Compilación Comercial (`COMMERCIAL_BUILD`)

Este documento describe todas las medidas de seguridad y licenciamiento que deben activarse en **`penScreen`** cuando se compile una versión comercial / freemium usando el flag `COMMERCIAL_BUILD`.

> **Restricción permanente del proyecto:** Todas las medidas descritas aquí utilizan únicamente frameworks nativos CPU (`Foundation`, `Security`, `CryptoKit`, `AppKit`, `CoreGraphics`, `Carbon`) con **0 % dependencia de Metal**.

---

## Cómo activar el flag de compilación comercial

`macos_native/build_dmg.sh` ya soporta el flag de compilación condicional `-D COMMERCIAL_BUILD` y firma con certificado *Developer ID*:

```bash
# Compilación comercial local (sin certificado Apple aún):
./macos_native/build_dmg.sh --commercial
# o equivalente:
COMMERCIAL_BUILD=1 ./macos_native/build_dmg.sh

# Compilación comercial lista para distribución (Developer ID + Hardened Runtime):
COMMERCIAL_BUILD=1 \
SIGNING_IDENTITY="Developer ID Application: Tu Nombre / Empresa (TEAMID)" \
./macos_native/build_dmg.sh
```

---

## Nivel 1 — Endurecimiento de compilación *(YA ACTIVO por defecto)*

Aplicado actualmente en `macos_native/build_dmg.sh` para todas las compilaciones:

- **`-O -whole-module-optimization`:** optimización global entre archivos Swift con inlining agresivo de funciones internas.
- **`-Xlinker -dead_strip` y `-Xlinker -dead_strip_dylibs`:** elimina código/datos inalcanzables y dependencias innecesarias.
- **`-module-name penScreen`:** unifica metadatos del módulo sin exponer nombres temporales de slices (`x86_64`/`arm64`).
- **`xcrun strip -S -x`:** elimina símbolos de depuración y todos los símbolos locales/internos de la tabla de símbolos (`nm`) antes de firmar el `.app`.

---

## Nivel 2 — Licenciamiento criptográfico + Keychain *(implementar antes de lanzar comercial)*

### 2.1 Activar compuertas PRO y PLUS con `#if COMMERCIAL_BUILD`

En `macos_native/Sources/LicenseManager.swift`, condicionar los candados de funciones al flag de compilación:

```swift
#if COMMERCIAL_BUILD
static let enforceProGate: Bool = true
static let enforcePlusGate: Bool = true
#else
static let enforceProGate: Bool = false
static let enforcePlusGate: Bool = false
#endif
```

### 2.2 Reemplazar validación de formato por recibos firmados (Ed25519) + servidor

Nunca confiar únicamente en el formato de la clave (`PENS-PRO-XXXX-...`) ni guardar el estado del plan en `UserDefaults` (donde cualquier usuario puede ejecutar `defaults write`).

**Arquitectura recomendada:**
1. **Proveedor de licencias / backend:** usar **LemonSqueezy**, **Paddle**, **Keygen.sh**, **Gumroad** o una API propia.
2. **Activación online:** el usuario ingresa su clave -> la app envía `{ license_key, machine_fingerprint, app_version }` por HTTPS al servidor.
3. **Recibo firmado offline (Ed25519):** el servidor responde un JSON firmado con su **clave privada Ed25519**:
   ```json
   {
     "plan": "plus_lifetime",
     "email": "cliente@dominio.com",
     "machine_id": "<SHA256 del IOPlatformUUID>",
     "issued_at": 1796748000,
     "expires_at": null,
     "revalidate_after": 1799340000
   }
   ```
4. **Verificación local con `CryptoKit` (incluido desde macOS 10.15, 0% Metal):**
   - Embeber únicamente la **clave pública Ed25519** (32 bytes) en la app.
   - Al iniciar y antes de usar funciones PRO/PLUS, verificar:
     1. Firma Ed25519 válida sobre el payload exacto.
     2. `machine_id` coincide con el hash del `IOPlatformUUID` local.
     3. Fecha de expiración (`expires_at`) válida en suscripciones (con revalidación periódica online cada 7–14 días).
5. **Almacenamiento seguro en Keychain (`Security.framework`):**
   - Guardar el recibo firmado + firma en Keychain (`SecItemAdd` / `SecItemCopyMatching` con `kSecClassGenericPassword`, servicio `com.example.penScreen.license`) en lugar de `UserDefaults`.
   - *(Opcional alternativo)*: Si se distribuye por **Mac App Store**, sustituir todo lo anterior por **StoreKit 2** (`Transaction.currentEntitlements` con verificación criptográfica nativa de Apple).

---

## Nivel 3 — Firma Developer ID, Hardened Runtime y Notarización *(obligatorio para distribución pública)*

Con una cuenta **Apple Developer Program** (US\$99/año):

### 3.1 Certificado y Hardened Runtime
- Al definir `SIGNING_IDENTITY="Developer ID Application: ... (TEAMID)"`, `build_dmg.sh` aplica automáticamente `--options runtime --timestamp`.
- Revisar `macos_native/Release.entitlements` para confirmar que **NO** incluya entitlements de depuración o relajación innecesarios (`com.apple.security.get-task-allow`, `disable-library-validation`, `allow-dyld-environment-variables`).
- **Beneficios inmediatos:**
  - Bloquea `DYLD_INSERT_LIBRARIES` y carga de `.dylib` no firmadas.
  - Impide adjuntar `lldb`/depuradores al proceso en Macs con SIP activo.
  - Gatekeeper valida la integridad completa del binario.

### 3.2 Notarización y Grapado (*Stapling*) del `.dmg`
Agregar al final de `build_dmg.sh` cuando `COMMERCIAL_BUILD=1` y exista perfil de `notarytool`:

```bash
# 1) Crear perfil una sola vez en el Mac de compilación:
# xcrun notarytool store-credentials "penScreen-notary" \
#   --apple-id "tu@correo.com" --team-id "TU_TEAM_ID" --password "app-specific-password"

# 2) Notarizar y grapar el DMG en cada release comercial:
if [ "$COMMERCIAL_BUILD" = "1" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "=== Submitting DMG for Apple notarization ==="
  xcrun notarytool submit "$DMG_OUT" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait
  xcrun stapler staple "$DMG_OUT"
  xcrun stapler validate "$DMG_OUT"
fi
```

---

## Nivel 4 — Protecciones en tiempo de ejecución *(opcional avanzado)*

Para elevar aún más la dificultad contra parches locales cuando `COMMERCIAL_BUILD=1`:

### 4.1 Bloqueo de depurador (`PT_DENY_ATTACH`)
Solo bajo `#if COMMERCIAL_BUILD` (nunca en desarrollo):

```swift
#if COMMERCIAL_BUILD
import Darwin

func enableAntiDebug() {
    typealias PtraceType = @convention(c) (CInt, pid_t, caddr_t?, CInt) -> CInt
    guard let handle = dlopen(nil, RTLD_NOW),
          let sym = dlsym(handle, "ptrace") else { return }
    let ptraceFn = unsafeBitCast(sym, to: PtraceType.self)
    _ = ptraceFn(31 /* PT_DENY_ATTACH */, 0, nil, 0)
}
#endif
```

### 4.2 Verificación de integridad de firma propia (`SecCodeCheckValidity`)
Al arrancar en modo comercial, verificar que el bundle en ejecución sigue firmado con tu `Team ID` oficial y sin modificaciones:

```swift
#if COMMERCIAL_BUILD
import Security

func verifyOwnCodeSignature(expectedTeamID: String) -> Bool {
    var selfCode: SecCode?
    guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let code = selfCode else { return false }
    let reqString = "anchor apple generic and certificate leaf[subject.OU] = \"\(expectedTeamID)\""
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(reqString as CFString, [], &requirement) == errSecSuccess,
          let req = requirement else { return false }
    return SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), req) == errSecSuccess
}
#endif
```

### 4.3 Validaciones distribuidas (evitar punto único de parcheo)
En lugar de depender de una única función booleana `canUseProFeatures` fácil de parchear con `mov eax, 1; ret`, verificar el recibo firmado directamente al ejecutar acciones críticas (ej. al activar herramientas PRO/PLUS, exportar capturas o iniciar el modo multi-monitor).

---

## Checklist de verificación antes de publicar una versión comercial

Ejecutar contra el `.app` y `.dmg` finales:

```bash
# 1. Confirmar símbolos locales eliminados (no debe aparecer LicenseManager en nm local)
nm build/macos_native/penScreen.app/Contents/MacOS/penScreen | grep -i License || echo "OK: sin símbolos locales de licencia"

# 2. Confirmar 0% dependencia de Metal
otool -L build/macos_native/penScreen.app/Contents/MacOS/penScreen | grep -i Metal || echo "OK: sin Metal"

# 3. Verificar Hardened Runtime y firma Developer ID
codesign -dvv --entitlements - build/macos_native/penScreen.app

# 4. Verificar aceptación de Gatekeeper y ticket de notarización
spctl --assess --type execute --verbose build/macos_native/penScreen.app
xcrun stapler validate dist/penScreen-*.dmg
```
