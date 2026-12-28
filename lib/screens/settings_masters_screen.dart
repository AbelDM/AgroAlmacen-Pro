import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/master_models.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/drive_sync_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

class SettingsMastersScreen extends StatefulWidget {
  final VoidCallback onDataChanged;
  final int initialTabIndex;

  const SettingsMastersScreen({
    super.key,
    required this.onDataChanged,
    this.initialTabIndex = 0,
  });

  @override
  State<SettingsMastersScreen> createState() => _SettingsMastersScreenState();
}

class _SettingsMastersScreenState extends State<SettingsMastersScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<Partner> _partners = [];
  List<CropItem> _crops = [];
  List<FarmLocation> _locations = [];
  DriveSyncStatus _driveStatus = const DriveSyncStatus();
  bool _loading = true;
  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 3),
    );
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final partners = await DatabaseHelper.instance.getPartners();
    final crops = await DatabaseHelper.instance.getCrops();
    final locations = await DatabaseHelper.instance.getLocations();
    final driveStatus = await DriveSyncService.getStatus();
    if (mounted) {
      setState(() {
        _partners = partners;
        _crops = crops;
        _locations = locations;
        _driveStatus = driveStatus;
        _loading = false;
      });
    }
  }

  Future<void> _showPartnerDialog({Partner? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String role = existing?.role ?? 'Solicitante';
    String? defaultCrop = existing?.defaultCrop;
    String? defaultLocation = existing?.defaultLocation;

    final cropNames = _crops.map((c) => c.name).toList();
    if (defaultCrop != null && !cropNames.contains(defaultCrop)) {
      defaultCrop = null;
    }
    final locationNames = _locations.map((l) => l.name).toList();
    if (defaultLocation != null && !locationNames.contains(defaultLocation)) {
      defaultLocation = null;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Nuevo Solicitante / Proveedor' : 'Editar Registro'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nombre completo *',
                    hintText: 'Ej: Ing. Mariela, AgroInsumos SAC',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: const [
                    DropdownMenuItem(value: 'Solicitante', child: Text('Solicitante (Ingeniero)')),
                    DropdownMenuItem(value: 'Proveedor', child: Text('Proveedor')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => role = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: defaultCrop,
                  decoration: const InputDecoration(labelText: 'Cultivo habitual (opcional)'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Ninguno')),
                    ...cropNames.map(
                      (c) => DropdownMenuItem<String?>(value: c, child: Text(c)),
                    ),
                  ],
                  onChanged: (v) => setLocal(() => defaultCrop = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: defaultLocation,
                  decoration: const InputDecoration(labelText: 'Fundo habitual (opcional)'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Ninguno')),
                    ...locationNames.map(
                      (l) => DropdownMenuItem<String?>(value: l, child: Text(l)),
                    ),
                  ],
                  onChanged: (v) => setLocal(() => defaultLocation = v),
                ),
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
                if (nameCtrl.text.trim().isEmpty) return;
                await DatabaseHelper.instance.savePartner(
                  Partner(
                    id: existing?.id,
                    name: nameCtrl.text.trim(),
                    role: role,
                    defaultCrop: defaultCrop,
                    defaultLocation: defaultLocation,
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (saved == true) {
      await _loadAll();
      widget.onDataChanged();
    }
  }

  Future<void> _showSimpleNameDialog({
    required String title,
    required String hint,
    String initialValue = '',
    required Future<void> Function(String name) onSave,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: 'Nombre *', hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              await onSave(ctrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == true) {
      await _loadAll();
      widget.onDataChanged();
    }
  }

  Future<void> _syncToDrive({bool forceNewFile = false}) async {
    setState(() => _backupBusy = true);
    try {
      final res = forceNewFile
          ? await DriveSyncService.saveNewAndLinkToDrive(
              includePhotos: _driveStatus.includePhotos,
            )
          : await DriveSyncService.syncNow(
              includePhotos: _driveStatus.includePhotos,
            );
      final updatedStatus = await DriveSyncService.getStatus();
      if (mounted) {
        setState(() => _driveStatus = updatedStatus);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor:
                res.completed ? AppColors.primary : AppColors.textSecondary,
            content: Text(res.message),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al sincronizar con Google Drive: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _restoreFromDrive({bool useLinked = false}) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar desde Google Drive'),
        content: const Text(
          'Esta acción reemplazará los productos, movimientos, deudas, fotos y maestros locales con la copia seleccionada de Google Drive. ¿Desea continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, restaurar'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _backupBusy = true);
    try {
      final res = await DriveSyncService.restoreFromDrive(
        useLinkedUri: useLinked,
      );
      if (res.completed && mounted) {
        await _loadAll();
        widget.onDataChanged();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text(res.message),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al restaurar desde Drive: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _backupBusy = true);
    try {
      final file = await BackupService.exportAndShareBackup(
        includePhotos: _driveStatus.includePhotos,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Respaldo creado: ${file.path.split('/').last}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al exportar respaldo: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar copia de seguridad'),
        content: const Text(
          'Esta acción reemplazará los productos, movimientos, deudas y maestros actuales con los datos del archivo de respaldo seleccionado. ¿Desea continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, elegir archivo'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _backupBusy = true);
    try {
      final restored = await BackupService.pickAndRestoreBackup();
      if (restored && mounted) {
        await _loadAll();
        widget.onDataChanged();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Base de datos restaurada correctamente.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text('Error al restaurar: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _logout() async {
    await AuthService.instance.logout();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes, Maestros y Drive'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(icon: Icon(Icons.people_outline), text: 'Solicitantes'),
            Tab(icon: Icon(Icons.grass_rounded), text: 'Cultivos'),
            Tab(icon: Icon(Icons.location_on_outlined), text: 'Fundos'),
            Tab(icon: Icon(Icons.cloud_sync_outlined), text: 'Google Drive'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildPartnersTab(),
                _buildCropsTab(),
                _buildLocationsTab(),
                _buildBackupTab(),
              ],
            ),
    );
  }

  Widget _buildPartnersTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showPartnerDialog(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Agregar'),
      ),
      body: _partners.isEmpty
          ? const Center(child: Text('No hay solicitantes ni proveedores registrados.'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: _partners.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final p = _partners[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: p.role == 'Proveedor'
                          ? AppColors.infoContainer
                          : AppColors.primaryContainer,
                      child: Icon(
                        p.role == 'Proveedor'
                            ? Icons.local_shipping_outlined
                            : Icons.engineering_outlined,
                        color: p.role == 'Proveedor' ? AppColors.info : AppColors.primary,
                      ),
                    ),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      [
                        p.role,
                        if (p.defaultCrop != null && p.defaultCrop!.isNotEmpty)
                          'Cultivo: ${p.defaultCrop}',
                        if (p.defaultLocation != null &&
                            p.defaultLocation!.isNotEmpty)
                          'Fundo: ${p.defaultLocation}',
                      ].join(' • '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _showPartnerDialog(existing: p),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                          onPressed: () async {
                            await DatabaseHelper.instance.deletePartner(p.id!);
                            await _loadAll();
                            widget.onDataChanged();
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildCropsTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showSimpleNameDialog(
          title: 'Nuevo Cultivo',
          hint: 'Ej: Cebolla, Almácigo, Ajo...',
          onSave: (name) => DatabaseHelper.instance.saveCrop(CropItem(name: name)),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nuevo Cultivo'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        itemCount: _crops.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final c = _crops[i];
          return Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppColors.primaryContainer,
                child: Icon(Icons.grass_rounded, color: AppColors.primary),
              ),
              title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showSimpleNameDialog(
                      title: 'Editar Cultivo',
                      hint: 'Nombre del cultivo',
                      initialValue: c.name,
                      onSave: (name) => DatabaseHelper.instance.saveCrop(
                        CropItem(id: c.id, name: name),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    onPressed: () async {
                      await DatabaseHelper.instance.deleteCrop(c.id!);
                      await _loadAll();
                      widget.onDataChanged();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLocationsTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showSimpleNameDialog(
          title: 'Nuevo Fundo / Origen-Destino',
          hint: 'Ej: Fundo Cayma, Fundo Posada...',
          onSave: (name) => DatabaseHelper.instance.saveLocation(FarmLocation(name: name)),
        ),
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Nuevo Fundo'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        itemCount: _locations.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final loc = _locations[i];
          return Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppColors.primaryContainer,
                child: Icon(Icons.location_on_outlined, color: AppColors.primary),
              ),
              title: Text(loc.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showSimpleNameDialog(
                      title: 'Editar Fundo',
                      hint: 'Nombre del fundo',
                      initialValue: loc.name,
                      onSave: (name) => DatabaseHelper.instance.saveLocation(
                        FarmLocation(id: loc.id, name: name),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    onPressed: () async {
                      await DatabaseHelper.instance.deleteLocation(loc.id!);
                      await _loadAll();
                      widget.onDataChanged();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBackupTab() {
    final canRestore =
        AuthService.instance.currentUser?.role.canRestoreBackup ?? false;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Tarjeta dedicada de Sincronización con Google Drive
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.info.withValues(alpha: 0.4)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.infoContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.add_to_drive_rounded,
                        color: AppColors.info,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sincronizar con Google Drive',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Usa la cuenta de Google Drive de su teléfono',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _driveStatus.isLinked
                                ? Icons.cloud_done_rounded
                                : Icons.cloud_queue_rounded,
                            size: 18,
                            color: _driveStatus.isLinked
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _driveStatus.isLinked
                                  ? 'Archivo vinculado: ${_driveStatus.linkedFileName}'
                                  : 'Aún no hay archivo vinculado en Google Drive',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Última sincronización: ${_driveStatus.lastSyncDisplay}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _driveStatus.nextSyncHint,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _driveStatus.isAutoSyncActive
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_driveStatus.lastAutoSyncError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warningContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.warning),
                    ),
                    child: Text(
                      _driveStatus.lastAutoSyncError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: _driveStatus.autoSyncEnabled,
                        onChanged: _backupBusy
                            ? null
                            : (v) async {
                                await DriveSyncService.setAutoSyncEnabled(v);
                                final s = await DriveSyncService.getStatus();
                                if (mounted) setState(() => _driveStatus = s);
                              },
                        title: const Text(
                          'Sincronización automática',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          _driveStatus.isLinked
                              ? (_driveStatus.autoSyncEnabled
                                  ? 'Después de la 1ra vinculación, respalda automáticamente.'
                                  : 'Pausada (solo sincronización manual).')
                              : 'Se activará automáticamente al vincular Drive por primera vez.',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      if (_driveStatus.autoSyncEnabled) ...[
                        const SizedBox(height: 4),
                        const Text(
                          '¿Cada cuánto tiempo sincronizar?',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: DriveSyncStatus.intervalOptionsMinutes
                              .map((mins) {
                            return ChoiceChip(
                              label: Text(
                                DriveSyncStatus.formatInterval(mins),
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected:
                                  _driveStatus.autoSyncIntervalMinutes == mins,
                              onSelected: _backupBusy
                                  ? null
                                  : (_) async {
                                      await DriveSyncService
                                          .setAutoSyncIntervalMinutes(mins);
                                      final s =
                                          await DriveSyncService.getStatus();
                                      if (mounted) {
                                        setState(() => _driveStatus = s);
                                      }
                                    },
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _driveStatus.includePhotos,
                  onChanged: _backupBusy
                      ? null
                      : (v) async {
                          await DriveSyncService.setIncludePhotos(v);
                          final s = await DriveSyncService.getStatus();
                          if (mounted) setState(() => _driveStatus = s);
                        },
                  title: const Text(
                    'Incluir fotos de productos y guías',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Respalda también las fotos tomadas en almacén dentro del archivo de Drive.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.info,
                    ),
                    onPressed: _backupBusy ? null : () => _syncToDrive(),
                    icon: const Icon(Icons.cloud_sync_rounded),
                    label: Text(
                      _driveStatus.isLinked
                          ? 'Sincronizar ahora con Google Drive'
                          : 'Vincular y Guardar en Google Drive (1ra vez)',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _backupBusy
                        ? null
                        : () => _syncToDrive(forceNewFile: true),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Guardar nueva copia en Google Drive'),
                  ),
                ),
                if (canRestore) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _backupBusy
                          ? null
                          : () => _restoreFromDrive(
                                useLinked: _driveStatus.isLinked,
                              ),
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: const Text('Restaurar datos desde Google Drive'),
                    ),
                  ),
                ],
                if (_driveStatus.isLinked) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _backupBusy
                          ? null
                          : () async {
                              await DriveSyncService.unlinkDrive();
                              final s = await DriveSyncService.getStatus();
                              if (mounted) setState(() => _driveStatus = s);
                            },
                      icon: const Icon(Icons.link_off_rounded, size: 16),
                      label: const Text('Desvincular archivo'),
                    ),
                  ),
                ],
                if (_backupBusy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Copia local / Compartir por WhatsApp o Correo
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    Icon(Icons.shield_outlined, color: AppColors.primary, size: 26),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Respaldo Local y Compartir',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'También puede exportar un archivo .json para enviarlo por WhatsApp, correo o restaurarlo manualmente.',
                  style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _backupBusy ? null : _exportBackup,
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Exportar y Compartir Respaldo (.json)'),
                  ),
                ),
                const SizedBox(height: 10),
                if (canRestore)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _backupBusy ? null : _importBackup,
                      icon: const Icon(Icons.restore_rounded),
                      label: const Text('Importar / Restaurar desde archivo local'),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.lock_outline, size: 18, color: AppColors.textSecondary),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'La restauración completa de base de datos está reservada al Super Admin.',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Acerca de + Actualizar + Cerrar Sesión
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Acerca de AgroAlmacén Pro',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Versión 1.7.0 • Offline-First SQLite + Auto-Sync Google Drive\nGestión de Kardex agrícola con relación automática Ingeniero → Cultivo → Fundo, búsqueda sin importar tildes, reporte de stock con autor, libreta de notas generales con fecha y hora, auditoría de ediciones y estadísticas semanales/mensuales para el Jefe de Almacén, control simplificado de guías conformes, calculadora manual de pesaje, múltiples fotos por producto, deudas y reportes PDF / Excel.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final info = await UpdateService.checkForUpdate();
                      if (!mounted) return;
                      if (info != null) {
                        await UpdateService.showUpdateDialog(context, info);
                      } else {
                        final v = await UpdateService.getInstalledVersion();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.primary,
                            content: Text('Ya tienes la última versión (v$v).'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.system_update_rounded),
                    label: const Text('Buscar actualizaciones'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger),
                    ),
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Cerrar sesión / Cambiar de usuario'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
