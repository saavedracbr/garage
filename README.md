# Garage — Gestión de Mantenimientos y Ciclo de Vida Vehicular

Aplicación multiplataforma construida con **Flutter** (Android APK nativo + Flutter Web) y **Firebase** (Authentication + Cloud Firestore con caché persistente offline) para gestionar el historial, los costos en **Soles (S/)**, los vencimientos legales (**SOAT** y **Revisión Técnica CITV**) y el ciclo de vida de un **Kia Rio Hatchback UB 2012 (1.4 `G4FA` AT Bi-combustible GLP)** en Lima, Perú.

- **Repositorio:** `https://github.com/saavedracbr/garage` (`saavedracbr/garage`)
- **Dominio Web (GitHub Pages):** `https://garage.saavedracbr.com`
- **Paquete Android:** `com.saavedracbr.garage`

---

## Características principales (Fase 1)

- **Multiplataforma offline-first:** Un solo código Dart para Android y Web con caché persistente de Cloud Firestore (`garage-db`) para consultar y registrar servicios incluso sin conexión en el taller.
- **Privacidad y continuidad al cambiar de celular:** Todos los registros viven aislados bajo `users/{uid}/...` con reglas de seguridad estrictas en Firestore (`request.auth.uid == userId`). En un equipo nuevo basta iniciar sesión con Google para recuperar todo el historial.
- **Regla de cero PII en el repositorio público:** La placa, VIN, número de motor, talleres, piezas y costos reales **no están incluidos** en este código fuente; se ingresan en el asistente inicial y se guardan únicamente en la cuenta privada del usuario.
- **Pauta precargada editable (18 ítems):** Calibrada para **Kia Rio UB 2012 1.4 `G4FA` AT Bi-combustible GLP** en uso urbano severo (Lima), incluyendo:
  - Aceite de motor y filtro (`5W-30`, tensor hidráulico de cadena)
  - Filtros GLP (fase líquida y gaseosa), escaneo/calibración GLP y mangueras
  - Revisión de luz de válvulas y bujías (desgaste acelerado en GLP)
  - Aceite de caja automática **ATF SP-III** (4AT `A4CF1`)
  - Frenos, refrigerante y derivaciones T de GLP, filtros, faja de accesorios, cuerpo de aceleración, rotación/alineamiento y batería
  - **SOAT** y **Revisión Técnica Vehicular (CITV)** con ventana MTC según último dígito de placa
- **Motor dual de alertas y proyección:** Evalúa vencimientos por **kilometraje o tiempo (lo que ocurra primero)** estimando `km/día` a partir de las lecturas rápidas de odómetro, con radar dedicado al hito de **120,000 km**.
- **Notificaciones y respaldos:**
  - **Android:** Notificaciones locales nativas offline (`America/Lima`) para vencimientos por fecha, alertas proyectadas por km y recordatorio quincenal de odómetro.
  - **Web y Android:** Exportación en 1 toque a **Google Calendar / `.ics`**, **CSV**, **JSON** (con restauración validada) y **reporte imprimible / PDF** para mecánico o reventa.
- **Diseño Material 3 adaptativo:** Modo Claro/Oscuro automático según el sistema con acento **Rojo Señal**, cifras tabulares y alto contraste para exteriores o taller.

*(Fase 2 planificada: adjuntar fotos de boletas y registro de tanqueadas GLP/Gasolina).*

---

## Arquitectura del repositorio

```text
lib/
├── config/           # Constantes y configuración Firebase (databaseId: garage-db)
├── domain/           # Dart puro: modelos, plantilla 18 ítems, validadores, motor y contratos
├── services/         # Exportador (.ics, CSV, JSON, PDF) y notificaciones locales Android/Web
├── data/             # Repositorios en memoria (Vista previa) y Cloud Firestore / Auth
├── state/            # AppController (ChangeNotifier) y estado inmutable GarageState
└── ui/               # Tema Rojo Señal, pantallas (Estado, Historial, Plan, Costos) y modales
cloudrun/             # Servidor Node.js 22 sin dependencias para vista previa en Cloud Run
.github/workflows/
├── deploy-pages.yml  # Publica Flutter Web en GitHub Pages (CNAME: garage.saavedracbr.com)
└── release-android.yml # Compila APK Android (+ SHA-256) y lo publica en GitHub Releases
firestore.rules       # Reglas de seguridad estrictas por UID (sin correos personales)
firebase-blueprint.json
```

---

## Desarrollo local

Requisitos: **Flutter stable** (probado en `3.50.0` / Dart `3.14.0`), **Java 21** y **Android SDK** para compilar APK.

```bash
flutter pub get
flutter analyze
flutter test
```

### Compilaciones de producción

```bash
# Flutter Web (GitHub Pages / dominio raíz)
flutter build web --release --base-href "/"

# APK Android
flutter build apk --release
```

---

## Configuración de GitHub Pages y dominio propio (`garage.saavedracbr.com`)

1. En **GitHub → `saavedracbr/garage` → Settings → Pages**:
   - En **Build and deployment → Source**, selecciona **GitHub Actions**.
   - El workflow `.github/workflows/deploy-pages.yml` genera automáticamente `build/web/CNAME` con `garage.saavedracbr.com` y `404.html` para rutas SPA.
2. En el panel DNS de tu dominio **`saavedracbr.com`**, crea el siguiente registro **`CNAME`**:

| Tipo | Host / Nombre | Destino / Valor | TTL |
| :--- | :--- | :--- | :--- |
| **`CNAME`** | `garage` | `saavedracbr.github.io` | Automático / 3600 |

3. Una vez propagado el DNS, confirma en **Settings → Pages → Custom domain** que `garage.saavedracbr.com` esté verificado y activa **Enforce HTTPS**.
4. Asegúrate de que `garage.saavedracbr.com` figure en **Firebase Authentication → Authorized domains** (ya configurado en el proyecto Firebase vinculado).

---

## Distribución y firma del APK Android (GitHub Releases)

El workflow `.github/workflows/release-android.yml` se ejecuta al crear un tag `v*` o manualmente desde la pestaña **Actions**:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Publica `garage-android.apk` y `garage-android.apk.sha256` en **GitHub Releases**.

### Firma opcional de producción con GitHub Secrets

No subas nunca archivos `.jks`, `.keystore` ni `key.properties` al repositorio. Si deseas firmar tus releases con un keystore propio, registra estos **4 secrets** en **Settings → Secrets and variables → Actions**:

- `ANDROID_KEYSTORE_BASE64`: archivo `.jks` codificado en base64 (`base64 -w 0 upload-keystore.jks`).
- `ANDROID_KEYSTORE_PASSWORD`: contraseña del keystore.
- `ANDROID_KEY_ALIAS`: alias de la llave.
- `ANDROID_KEY_PASSWORD`: contraseña de la llave.

Si esos secrets no están configurados, Gradle genera automáticamente un APK instalable firmado con la llave `debug` de respaldo.

---

## Vista previa en Google Cloud Run

La carpeta `cloudrun/` contiene un servidor estático Node.js 22 sin dependencias (`server.js`) con encabezado `Cross-Origin-Opener-Policy: same-origin-allow-popups` (compatible con popups de Google Sign-In) y fallback SPA a `index.html`.
