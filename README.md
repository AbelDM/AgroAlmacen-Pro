# AgroAlmacén Pro

Aplicativo móvil Android **100% offline-first** desarrollado en **Flutter + SQLite** para la gestión integral de almacén (**Kardex**) de fertilizantes y agroquímicos en campo agrícola.

---

## Descargar APK (por versiones)

Descarga la última versión instalable (`.apk`) o versiones anteriores desde **GitHub Releases**:

- 👉 **[Descargar última versión (Releases)](https://github.com/AbelDM/AgroAlmacen-Pro/releases)**

Cada release incluye dos variantes firmadas y alineadas a 16 KB (compatibles con Android 8–16 / HyperOS):
- **`AgroAlmacen-Pro-vX.Y.Z_arm64.apk`** *(Recomendado, más liviano ~25 MB — teléfonos Android modernos 64 bits)*.
- **`AgroAlmacen-Pro-vX.Y.Z.apk`** *(Universal ARM — compatible con equipos de 32 y 64 bits)*.

### Instalación y actualización en Android
1. Descarga el archivo `.apk` en tu teléfono Android.
2. Ábrelo desde tu gestor de archivos o navegador.
3. Si es la primera vez, habilita *"Instalar apps de orígenes desconocidos"* y confirma.
4. Al publicar una nueva versión, la app avisa automáticamente en el Inicio y **actualiza sobre la versión anterior sin perder ningún dato**.

---

## Control de Usuarios y Roles (3 niveles)

| Rol | Usuario inicial | PIN inicial | Permisos y flujo principal |
| :--- | :---: | :---: | :--- |
| **Super Admin** | `admin` | `1234` | Acceso total al sistema, catálogo, movimientos, todos los roles de usuarios, maestros, Google Drive y restauración de backups. *(Cuenta oculta para Jefe y Ayudantes).* |
| **Jefe de Almacén** | `jefe` | `1234` | Registra por **única vez el Stock Inicial** por peso/volumen total, gestiona catálogo y maestros, crea y administra **Ayudantes de Almacén**, visualiza **Estadísticas semanales/mensuales**, revisa el **Control de Ediciones**, confirma **guías recibidas conformes** y genera reportes PDF/Excel. |
| **Ayudante de Almacén** | `ayudante` | `1234` | Registra **Salidas** (botón prioritario) e **Ingresos**, edita movimientos para corregir errores (con auditoría), adjunta fotos de Guías/Facturas/Solicitudes, registra firmas (Proveedor y Empresa) y entrega al Jefe, usa la Calculadora de Pesaje, anota en Notas Generales, sincroniza con Google Drive y genera reportes PDF/Excel. |

> *Cada usuario puede cambiar su propio PIN desde el menú de cuenta (`Mi cuenta → Cambiar mi PIN`).*

---

## Características principales (v1.8.0)

### 1. Kardex Inteligente con Doble Unidad y Hora Exacta
- **Salidas (operación principal):** botón destacado `- SALIDA` primero. Permite despachar tanto en **presentaciones enteras** (`Sacos`, `Bolsas`, `Cajas`, `Bidones`) como en **peso/volumen** (`kg`, `g`, `L`, `mL`), sin requerir número de comprobante (despacho interno a fundos) y sin firma innecesaria.
- **Ingresos:** registro en unidades de presentación con conversión automática a unidad base (`kg` o `L`), adjuntando **foto de Guía de Remisión, foto de Factura o ambas**.
- **Hora exacta:** todos los ingresos, salidas, firmas y ediciones guardan fecha y hora exacta (`dd/MM/yyyy • HH:mm`).
- **Relación automática Ingeniero → Cultivo → Fundo:**
  - `Ing. Mariela` → **Cebolla** + **Fundo Posada**
  - `Ing. Noni Nony` → **Almácigo** + **Fundo Cayma**
  - Al seleccionar al ingeniero, el cultivo y fundo se completan automáticamente (configurable en *Ajustes → Solicitantes*).
- **Edición de movimientos con recálculo y auditoría:** si ocurre un error en un ingreso o salida, se puede editar y el sistema recalcula el Kardex, el stock y cualquier deuda vinculada, registrando automáticamente **fecha, hora, usuario y detalle del cambio** para control del Jefe.

### 2. Búsqueda sin importar tildes
- En todo el sistema (Catálogo, Kardex, selector de productos, Calculadora de Pesaje, Stock Inicial, Guías y Notas Generales), escribir sin tildes (ej. `acido borico`, `fosfato monopotasico`, `almacigo`) encuentra exactamente `Ácido bórico`, `Fosfato Monopotásico`, `Almácigo`, etc.

### 3. Control de Stock Insuficiente y Deudas de Almacén (Backorder)
- Si una salida excede el stock físico disponible, el sistema despacha lo disponible (dejando el saldo en `0`) y crea automáticamente una **Deuda / Pendiente de entrega** vinculada al solicitante, cultivo y fundo.
- Cuando ingresa nueva mercadería de un producto con deuda, alerta automáticamente y permite saldar de forma **parcial o total**, generando el movimiento en el Kardex y actualizando el estado de la salida.

### 4. Control de Guías, Firmas y Notificaciones
- **Flujo de 3 pasos en Ingresos:** `1. Firma para el proveedor` → `2. Firma para la empresa` → `3. Entrega / Recepción conforme por el Jefe de Almacén`, guardando quién firmó y la hora exacta.
- **Vista simplificada para el Jefe de Almacén:** ve el estado de las firmas del ayudante en modo lectura y cuenta con un único botón directo para confirmar **«Recibido conforme (Jefe)»**.
- **Centro de Notificaciones:** avisa paso por paso cuántos ingresos tienen firmas/entregas incompletas (ej. *«Falta 1 de 3: Entrega firmada al Jefe»*), salidas por despachar, deudas activas y stock bajo.

### 5. Panel de Estadísticas y Control para el Jefe de Almacén
- **Estadísticas semanales y mensuales** (`Esta Semana`, `Semana Anterior`, `Este Mes`, `Mes Anterior`):
  - Totales de salidas e ingresos en `kg` y `L` y cantidad de productos movidos.
  - Ranking de **productos que más salieron** y **productos que más ingresaron** (con desglose en envases).
  - Consumo agrupado por **Fundo / Destino** y por **Cultivo**.
- **Control de Ediciones:** bitácora completa de todas las correcciones realizadas sobre ingresos o salidas con fecha, hora, responsable y campos modificados.

### 6. Catálogo con Múltiples Fotos, Calculadora Manual y Notas Generales
- **Catálogo precargado (30 productos):** 27 Fertilizantes y 3 Agroquímicos (`Vitaris`, `Nutrisorb`, `Zurich`).
- **Múltiples fotos por producto:** permite guardar varias fotos por producto (útil cuando distintos proveedores entregan sacos/bolsas con diferente diseño), ampliables con zoom y desplazamiento en galería.
- **Calculadora de Pesaje (entrada manual):** calcula envases completos, peso suelto, conversión a gramos/mL y tara de balde, o acumula múltiples pesajes en balanza para pasarlos directo a una Salida.
- **Notas Generales con control de autor y estado Realizado:**
  - Libreta libre para anotar novedades, recordatorios o incidencias del almacén con fecha, hora exacta y autor.
  - **Solo el usuario que creó la nota puede editarla o eliminarla** (para los demás usuarios aparece protegida contra edición).
  - **Marcar como Realizado (`✓`):** cualquier nota puede marcarse como realizada (registrando quién y cuándo la completó) y filtrarse entre *Todas*, *Pendientes* y *Realizadas*.

### 7. Reportes PDF / Excel (`.xlsx`) y Google Drive Auto-Sync
- **Reportes exportables:** **Kardex de Movimientos**, **Stock Actual** (incluye **quién elaboró el reporte** en vista previa, PDF y Excel) y **Deudas / Pendientes**, con filtros combinables por día, semana, mes, rango de fechas, producto, categoría, cultivo, fundo y solicitante.
- **Nombres de archivos con fecha `día-mes-año`:** todos los archivos descargados o exportados (PDF, Excel `.xlsx` y respaldos `.json`) usan el orden `dd-MM-yyyy` (ej. `Stock_Actual_AgroAlmacen_30-12-2026_1147.pdf`) para una lectura más clara.
- **Google Drive Auto-Sync:** vincula una sola vez tu archivo en Google Drive y configura la sincronización automática periódica (`Cada 5 min`, `15 min`, `30 min`, `1 hora`, `6 horas`, `24 horas` o `Solo manual`), incluyendo fotos, notas (con su estado realizado) e historial de ediciones, además de subir reportes PDF/Excel directamente a Drive.

---

## Compilación local y pruebas

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

El APK compilado se genera en `build/app/outputs/flutter-apk/app-release.apk`.

## Publicar nuevas versiones (Releases automáticos)

El repositorio incluye un flujo de GitHub Actions (`.github/workflows/release-apk.yml`) que corre `flutter analyze`, `flutter test`, compila los APKs firmados (universal + `arm64`), verifica alineación de 16 KB y firma v1/v2/v3, y publica el Release automáticamente al subir una etiqueta `v*`:

1. Actualiza `version:` en `pubspec.yaml` (ej. `1.8.0+12`), `UpdateService.fallbackVersion` y `MainActivity.kt`.
2. Crea y sube la etiqueta:
   ```bash
   git tag v1.8.0
   git push origin main
   git push origin v1.8.0
   ```
3. GitHub Actions publicará el Release con ambos APKs listos para descargar e instalar sobre versiones previas sin perder datos.
