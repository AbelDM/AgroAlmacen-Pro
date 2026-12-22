import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/master_models.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

class SettingsMastersScreen extends StatefulWidget {
  final VoidCallback onDataChanged;

  const SettingsMastersScreen({super.key, required this.onDataChanged});

  @override
  State<SettingsMastersScreen> createState() => _SettingsMastersScreenState();
}

class _SettingsMastersScreenState extends State<SettingsMastersScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<Partner> _partners = [];
  List<CropItem> _crops = [];
  List<FarmLocation> _locations = [];
  bool _loading = true;
  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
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
    if (mounted) {
      setState(() {
        _partners = partners;
        _crops = crops;
        _locations = locations;
        _loading = false;
      });
    }
  }

  Future<void> _showPartnerDialog({Partner? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String role = existing?.role ?? 'Solicitante';
    String? defaultCrop = existing?.defaultCrop;

    final cropNames = _crops.map((c) => c.name).toList();
    if (defaultCrop != null && !cropNames.contains(defaultCrop)) {
      defaultCrop = null;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Nuevo Solicitante / Proveedor' : 'Editar Registro'),
          content: Column(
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
            ],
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

  Future<void> _exportBackup() async {
    setState(() => _backupBusy = true);
    try {
      final file = await BackupService.exportAndShareBackup();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes y Maestros'),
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
            Tab(icon: Icon(Icons.backup_outlined), text: 'Respaldo'),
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
                      p.defaultCrop != null
                          ? '${p.role} • Cultivo: ${p.defaultCrop}'
                          : p.role,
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    Icon(Icons.shield_outlined, color: AppColors.primary, size: 28),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Copia de Seguridad Local',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'AgroAlmacén Pro trabaja 100% sin internet y guarda todos los datos en su teléfono. Exporte periódicamente una copia de seguridad y guárdela en WhatsApp, Google Drive o su correo para nunca perder su Kardex.',
                  style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _backupBusy ? null : _exportBackup,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: const Text('Exportar y Compartir Respaldo (.json)'),
                  ),
                ),
                const SizedBox(height: 12),
                if (AuthService.instance.currentUser?.role.canRestoreBackup ?? false)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _backupBusy ? null : _importBackup,
                      icon: const Icon(Icons.restore_rounded),
                      label: const Text('Importar / Restaurar Respaldo'),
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
                if (_backupBusy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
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
                  'Versión 1.2.1 • Offline-First SQLite\nGestión de Kardex agrícola con stock inicial único por peso total, cálculo de sacos y sobrantes, control de 3 roles, deudas, reportes PDF / Excel y actualización directa sin pérdida de datos.',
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
              ],
            ),
          ),
        ),
      ],
    );
  }
}
