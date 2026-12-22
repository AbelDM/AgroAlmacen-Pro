# AgroAlmacén Pro

Aplicativo móvil Android **100% offline-first** desarrollado en **Flutter + SQLite** para la gestión de almacén (**Kardex**) de fertilizantes y agroquímicos en campo agrícola.

## Descargar APK (por versiones)

Puedes descargar la última versión instalable (`.apk`) o versiones anteriores desde la sección de **Releases**:

- 👉 **[Descargar última versión (Releases)](https://github.com/AbelDM/AgroAlmacen-Pro/releases)**

### Instalación en Android
1. Descarga el archivo `AgroAlmacen-Pro-vX.Y.Z.apk` en tu teléfono Android.
2. Ábrelo desde tu gestor de archivos o navegador.
3. Si Android lo solicita, habilita *"Instalar apps de orígenes desconocidos"* y confirma la instalación.

---

## Características principales

- **Control de usuarios y roles (3 niveles):**
  - **Super Admin** (`admin` / PIN inicial `1234`): acceso total a toda la aplicación, gestión de usuarios de todos los roles, catálogo, stock, eliminación de movimientos, maestros y respaldo/restauración.
  - **Jefe de Almacén** (`jefe` / PIN inicial `1234`): gestiona stock y catálogo, consulta/genera reportes PDF y Excel, administra maestros, exporta respaldos y **crea/administra usuarios Ayudante(s) de Almacén**.
  - **Ayudante de Almacén** (`ayudante` / PIN inicial `1234`): registra ingresos y salidas de productos, atiende entregas pendientes y consulta/genera reportes PDF y Excel.
- **100% Offline-First (SQLite local):** funciona en campo sin depender de internet ni servidores externos.
- **Lógica de doble unidad (presentación ↔ peso/volumen):**
  - **Ingresos:** se registran por cantidad de presentaciones (`Sacos`, `Bolsas`, `Cajas`, `Bidones`) y se convierten automáticamente a la unidad base (`kg` o `L`).
  - **Salidas:** se registran en peso o volumen total (`kg`, `g`, `L`, `mL`), convirtiendo gramos a kilos automáticamente (`g / 1000`).
  - **Saldo:** cálculo dinámico e histórico por movimiento + equivalente aproximado en presentaciones.
- **Control de Stock Insuficiente y Deudas de Almacén (Backorder):**
  - Si una salida excede el stock físico disponible, despacha lo disponible (dejando el saldo en `0`) y registra el faltante en **Pendientes / Deudas** asociado a la guía, solicitante, cultivo y fundo.
  - Al ingresar nueva mercadería de un producto con deuda, el sistema alerta automáticamente y permite saldar de forma **total o parcial**, generando el movimiento correspondiente en el Kardex.
- **Catálogo precargado (30 productos):**
  - 27 Fertilizantes (Azufertil, Urea, Nitratos, Sulfatos, Fosfatos, Kelkat, Micro Max, Ultraferro, etc.) y 3 Agroquímicos (`Vitaris`, `Nutrisorb`, `Zurich`).
  - Alta y edición de productos con **foto desde cámara o galería** y stock mínimo de alerta.
- **Maestros precargados y editables:**
  - Solicitantes/Proveedores (`Ing. Mariela` → Cebolla, `Ing. Noni Nony` → Almácigo).
  - Cultivos (`Cebolla`, `Almácigo`) y Fundos (`Fundo Cayma`, `Fundo Posada`).
- **Reportes y Exportación real (PDF y Excel `.xlsx`):**
  - Filtros por **Día**, **Semana actual**, **Semana anterior**, **Mes actual** o **Rango de fechas**, combinables por producto, categoría, cultivo, fundo y solicitante.
  - Reportes de **Movimientos (Kardex)**, **Stock Actual** y **Deudas / Pendientes**, con vista previa en pantalla y botones para guardar/compartir en **PDF** (con fuentes locales embebidas para tildes y `ñ`) y **Excel `.xlsx`**.
- **Copia de Seguridad Local:** exportación e importación atómica en `.json` para respaldar el Kardex en WhatsApp, Drive o correo.

---

## Compilación local

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

El APK compilado se genera en `build/app/outputs/flutter-apk/app-release.apk`.

## Publicar nuevas versiones (Releases automáticos)

El repositorio incluye un flujo de GitHub Actions (`.github/workflows/release-apk.yml`). Para generar una nueva versión descargable:

1. Actualiza `version:` en `pubspec.yaml` (ej. `1.1.0+2`).
2. Crea y sube una etiqueta con prefijo `v`:
   ```bash
   git tag v1.1.0
   git push origin v1.1.0
   ```
3. GitHub Actions ejecutará las pruebas, compilará el APK de release y creará automáticamente el Release con `AgroAlmacen-Pro-v1.1.0.apk` listo para descargar.
