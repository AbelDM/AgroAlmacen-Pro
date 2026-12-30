import 'dart:convert';
import 'package:crypto/crypto.dart';

enum UserRole {
  superAdmin('super_admin', 'Super Admin'),
  warehouseManager('jefe_almacen', 'Jefe de Almacén'),
  warehouseAssistant('ayudante_almacen', 'Ayudante de Almacén');

  final String code;
  final String label;

  const UserRole(this.code, this.label);

  static UserRole fromCode(String code) {
    for (final role in UserRole.values) {
      if (role.code == code) return role;
    }
    return UserRole.warehouseAssistant;
  }

  /// Permisos completos de la app.
  bool get isSuperAdmin => this == UserRole.superAdmin;
  bool get isWarehouseManager => this == UserRole.warehouseManager;
  bool get isWarehouseAssistant => this == UserRole.warehouseAssistant;

  /// Gestión de productos del catálogo (crear, editar, stock mínimo, fotos).
  bool get canManageProducts =>
      this == UserRole.superAdmin || this == UserRole.warehouseManager;

  /// Ingresar el stock inicial (por única vez y por peso total).
  bool get canSetInitialStock =>
      this == UserRole.superAdmin || this == UserRole.warehouseManager;

  /// Registrar ingresos y salidas diarios de almacén.
  /// El Jefe ingresa solo el stock inicial; a partir de allí el Ayudante (y Super Admin) opera entradas/salidas.
  bool get canRegisterMovements =>
      this == UserRole.superAdmin || this == UserRole.warehouseAssistant;

  /// Editar ingresos o salidas ya registrados para corregir errores de captura.
  bool get canEditMovements =>
      this == UserRole.superAdmin ||
      this == UserRole.warehouseManager ||
      this == UserRole.warehouseAssistant;

  /// Regularizar/saldar entregas pendientes de deudas.
  bool get canSettleDebts =>
      this == UserRole.superAdmin || this == UserRole.warehouseAssistant;

  /// Eliminar entradas o salidas del Kardex (con advertencia y notificación al Jefe).
  /// El Stock Inicial solo puede ser eliminado por Super Admin.
  bool get canDeleteMovements =>
      this == UserRole.superAdmin ||
      this == UserRole.warehouseManager ||
      this == UserRole.warehouseAssistant;

  /// Ver y generar reportes PDF y Excel.
  bool get canViewAndExportReports => true;

  /// Gestionar maestros (Solicitantes, Cultivos, Fundos).
  bool get canManageMasters =>
      this == UserRole.superAdmin || this == UserRole.warehouseManager;

  /// Exportar copia de seguridad local y sincronizar con Google Drive.
  bool get canExportBackup => true;

  /// Restaurar / sobrescribir toda la base de datos desde backup (solo Super Admin).
  bool get canRestoreBackup => this == UserRole.superAdmin;

  /// Acceso a la pantalla de administración de usuarios.
  bool get canManageUsers =>
      this == UserRole.superAdmin || this == UserRole.warehouseManager;

  /// Puede ver cuentas de Super Admin en listados.
  bool get canSeeSuperAdmins => this == UserRole.superAdmin;

  /// Roles que este usuario tiene permitido crear o administrar.
  List<UserRole> get assignableRoles {
    switch (this) {
      case UserRole.superAdmin:
        return UserRole.values;
      case UserRole.warehouseManager:
        return const [UserRole.warehouseAssistant];
      case UserRole.warehouseAssistant:
        return const [];
    }
  }

  /// Verifica si este rol puede crear, editar, activar/desactivar o resetear el PIN de [targetRole].
  bool canManageRole(UserRole targetRole) {
    return assignableRoles.contains(targetRole);
  }

  String get permissionsSummary {
    switch (this) {
      case UserRole.superAdmin:
        return 'Acceso total: usuarios de todos los roles, stock inicial, salidas/ingresos, catálogo, deudas, reportes, maestros y Google Drive.';
      case UserRole.warehouseManager:
        return 'Registra por única vez el stock inicial, gestiona catálogo y maestros, recibe notificaciones de ediciones/eliminaciones, revisa estadísticas, confirma guías conformes, genera reportes y crea Ayudantes.';
      case UserRole.warehouseAssistant:
        return 'Registra, edita o elimina salidas e ingresos (con auditoría para el Jefe), atiende deudas, genera reportes PDF/Excel y sincroniza con Google Drive.';
    }
  }
}

class AppUser {
  final int? id;
  final String username;
  final String fullName;
  final UserRole role;
  final String pinHash;
  final bool isActive;
  final String? createdBy;
  final String createdAt;
  final String updatedAt;

  const AppUser({
    this.id,
    required this.username,
    required this.fullName,
    required this.role,
    required this.pinHash,
    this.isActive = true,
    this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  static String hashPin(String username, String pin) {
    final normalizedUser = username.trim().toLowerCase();
    final raw = 'AgroAlmacenPro::$normalizedUser::${pin.trim()}';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  bool verifyPin(String pin) {
    return pinHash == hashPin(username, pin);
  }

  AppUser copyWith({
    int? id,
    String? username,
    String? fullName,
    UserRole? role,
    String? pinHash,
    bool? isActive,
    String? createdBy,
    String? createdAt,
    String? updatedAt,
  }) {
    return AppUser(
      id: id ?? this.id,
      username: username ?? this.username,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      pinHash: pinHash ?? this.pinHash,
      isActive: isActive ?? this.isActive,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'username': username.trim().toLowerCase(),
        'full_name': fullName.trim(),
        'role': role.code,
        'pin_hash': pinHash,
        'is_active': isActive ? 1 : 0,
        'created_by': createdBy,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory AppUser.fromMap(Map<String, Object?> map) => AppUser(
        id: map['id'] as int?,
        username: map['username'] as String,
        fullName: map['full_name'] as String,
        role: UserRole.fromCode(map['role'] as String),
        pinHash: map['pin_hash'] as String,
        isActive: ((map['is_active'] as num?) ?? 1).toInt() == 1,
        createdBy: map['created_by'] as String?,
        createdAt: map['created_at'] as String,
        updatedAt: map['updated_at'] as String,
      );
}
