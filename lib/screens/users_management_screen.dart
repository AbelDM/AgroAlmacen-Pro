import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

class UsersManagementScreen extends StatefulWidget {
  const UsersManagementScreen({super.key});

  @override
  State<UsersManagementScreen> createState() => _UsersManagementScreenState();
}

class _UsersManagementScreenState extends State<UsersManagementScreen> {
  List<AppUser> _users = [];
  bool _loading = true;

  AppUser get _actor => AuthService.instance.currentUser!;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getUsersVisibleTo(_actor);
    if (mounted) {
      setState(() {
        _users = list;
        _loading = false;
      });
    }
  }

  Color _roleColor(UserRole role) {
    switch (role) {
      case UserRole.superAdmin:
        return const Color(0xFF4A148C);
      case UserRole.warehouseManager:
        return AppColors.primary;
      case UserRole.warehouseAssistant:
        return AppColors.info;
    }
  }

  Future<void> _showUserForm({AppUser? existing}) async {
    final assignable = _actor.role.assignableRoles;
    if (assignable.isEmpty) return;

    final isEditing = existing != null;
    final usernameCtrl = TextEditingController(text: existing?.username ?? '');
    final fullNameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final pinCtrl = TextEditingController();
    UserRole selectedRole =
        isEditing ? existing.role : assignable.last; // Para Jefe: Ayudante; para Super Admin: Ayudante por defecto
    bool isActive = existing?.isActive ?? true;
    String? errorMsg;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(isEditing ? 'Editar Usuario' : 'Nuevo Usuario'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: usernameCtrl,
                  enabled: !isEditing,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Usuario (sin espacios) *',
                    hintText: 'Ej: carlos, ayudante2',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: fullNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nombre completo *',
                    hintText: 'Ej: Carlos Quispe',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<UserRole>(
                  initialValue: assignable.contains(selectedRole)
                      ? selectedRole
                      : assignable.first,
                  decoration: const InputDecoration(labelText: 'Rol del usuario *'),
                  items: assignable
                      .map((r) => DropdownMenuItem(
                            value: r,
                            child: Text(r.label),
                          ))
                      .toList(),
                  onChanged: assignable.length == 1
                      ? null
                      : (v) {
                          if (v != null) setLocal(() => selectedRole = v);
                        },
                ),
                const SizedBox(height: 6),
                Text(
                  selectedRole.permissionsSummary,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isEditing
                        ? 'Nuevo PIN / Clave (dejar vacío para mantener)'
                        : 'PIN / Clave inicial (mín. 4 caracteres) *',
                    hintText: 'Ej: 4580',
                  ),
                ),
                if (isEditing) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Usuario activo'),
                    subtitle: const Text('Desactivar impide iniciar sesión'),
                    value: isActive,
                    onChanged: (v) => setLocal(() => isActive = v),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () async {
                try {
                  if (isEditing) {
                    await DatabaseHelper.instance.updateUser(
                      actor: _actor,
                      targetUserId: existing.id!,
                      fullName: fullNameCtrl.text,
                      role: selectedRole,
                      isActive: isActive,
                      newPin: pinCtrl.text,
                    );
                  } else {
                    await DatabaseHelper.instance.createUser(
                      actor: _actor,
                      username: usernameCtrl.text,
                      fullName: fullNameCtrl.text,
                      role: selectedRole,
                      pin: pinCtrl.text,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  setLocal(() {
                    errorMsg = e.toString().replaceFirst('Bad state: ', '').replaceFirst('Invalid argument(s): ', '');
                  });
                }
              },
              child: Text(isEditing ? 'Guardar' : 'Crear Usuario'),
            ),
          ],
        ),
      ),
    );

    usernameCtrl.dispose();
    fullNameCtrl.dispose();
    pinCtrl.dispose();

    if (saved == true) {
      await _loadUsers();
      await AuthService.instance.refreshCurrentUser();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text(
              isEditing ? 'Usuario actualizado correctamente.' : 'Nuevo usuario creado.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(AppUser target) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar usuario'),
        content: Text(
          '¿Eliminar la cuenta de ${target.fullName} (@${target.username})?\n\n'
          'Los movimientos previos registrados por este usuario se conservarán en el Kardex.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DatabaseHelper.instance.deleteUser(
        actor: _actor,
        targetUserId: target.id!,
      );
      await _loadUsers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text(e.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = _actor.role.assignableRoles.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de Usuarios'),
      ),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              onPressed: () => _showUserForm(),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(
                _actor.role.isWarehouseManager
                    ? 'Nuevo Ayudante'
                    : 'Nuevo Usuario',
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
              children: [
                // Banner informativo de alcance según rol actual
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.verified_user_outlined, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tu rol: ${_actor.role.label}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _actor.role.isSuperAdmin
                                  ? 'Puedes crear, editar, desactivar o eliminar usuarios de cualquier rol (Super Admin, Jefe de Almacén y Ayudante de Almacén).'
                                  : 'Como Jefe de Almacén puedes crear y administrar cuentas de Ayudantes de Almacén.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ..._users.map(_buildUserCard),
              ],
            ),
    );
  }

  Widget _buildUserCard(AppUser u) {
    final isSelf = u.id == _actor.id;
    final canManageThis = _actor.role.canManageRole(u.role);
    final roleColor = _roleColor(u.role);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: roleColor.withValues(alpha: 0.14),
                child: Icon(
                  u.role.isSuperAdmin
                      ? Icons.admin_panel_settings_rounded
                      : (u.role.isWarehouseManager
                          ? Icons.manage_accounts_rounded
                          : Icons.inventory_rounded),
                  color: roleColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            u.fullName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'TÚ',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${u.username} • ${u.role.label}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: roleColor,
                      ),
                    ),
                    if (!u.isActive)
                      const Text(
                        'Cuenta inactiva',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.danger,
                        ),
                      ),
                  ],
                ),
              ),
              if (canManageThis) ...[
                IconButton(
                  tooltip: 'Editar usuario',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _showUserForm(existing: u),
                ),
                if (!isSelf)
                  IconButton(
                    tooltip: 'Eliminar usuario',
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    onPressed: () => _confirmDelete(u),
                  ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
