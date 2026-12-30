import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/master_models.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

enum _NoteFilter { all, pending, completed }

/// Libreta privada de anotaciones libres del usuario con fecha y hora exacta.
/// - Cada usuario ve únicamente sus propias notas (el Jefe no ve las del Ayudante ni viceversa).
/// - Las notas marcadas como realizadas se agrupan en un acordeón colapsable.
class GeneralNotesScreen extends StatefulWidget {
  const GeneralNotesScreen({super.key});

  @override
  State<GeneralNotesScreen> createState() => _GeneralNotesScreenState();
}

class _GeneralNotesScreenState extends State<GeneralNotesScreen> {
  final _db = DatabaseHelper.instance;
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  _NoteFilter _filter = _NoteFilter.all;
  List<WarehouseNote> _notes = [];

  int? get _currentUserId => AuthService.instance.currentUser?.id;

  String get _currentActorLabel {
    final actor = AuthService.instance.currentUser;
    if (actor == null) return 'Usuario';
    return '${actor.fullName} (${actor.role.label})';
  }

  bool _canEditNote(WarehouseNote note) {
    return note.canEditBy(
      userId: _currentUserId,
      userLabel: _currentActorLabel,
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    bool? completedFilter;
    if (_filter == _NoteFilter.pending) {
      completedFilter = false;
    } else if (_filter == _NoteFilter.completed) {
      completedFilter = true;
    }
    final items = await _db.getWarehouseNotes(
      searchQuery: _searchCtrl.text,
      isCompletedFilter: completedFilter,
      ownerUserId: _currentUserId,
      ownerUserLabel: _currentActorLabel,
    );
    if (!mounted) return;
    setState(() {
      _notes = items;
      _loading = false;
    });
  }

  Future<void> _openEditor({WarehouseNote? existing}) async {
    if (existing != null && !_canEditNote(existing)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          content: Text(
            'Solo ${existing.createdByUser ?? 'el autor'} puede editar esta anotación.',
          ),
        ),
      );
      return;
    }

    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final contentCtrl = TextEditingController(text: existing?.content ?? '');
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              existing == null ? Icons.note_add_outlined : Icons.edit_note,
              color: AppColors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                existing == null ? 'Nueva anotación' : 'Editar anotación',
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null
                      ? 'Se guardará de forma privada con tu usuario, fecha y hora actual.'
                      : 'Creada: ${Formatters.dateTimeDisplay(existing.createdAt)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Título o asunto (opcional)',
                    hintText: 'Ej: Llegada de camión, stock dañado, pedido...',
                    prefixIcon: Icon(Icons.title),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: contentCtrl,
                  minLines: 4,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Anotación *',
                    hintText:
                        'Escribe aquí cualquier novedad o recordatorio del almacén...',
                    alignLabelWithHint: true,
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Escriba el contenido de la anotación'
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(ctx, true);
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved != true) return;

    try {
      if (existing == null) {
        await _db.insertWarehouseNote(
          title: titleCtrl.text,
          content: contentCtrl.text,
          createdByUserId: _currentUserId,
          createdByUser: _currentActorLabel,
        );
      } else {
        await _db.updateWarehouseNote(
          id: existing.id!,
          title: titleCtrl.text,
          content: contentCtrl.text,
          actorUserId: _currentUserId,
          actorUserLabel: _currentActorLabel,
        );
      }
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null
                ? 'Anotación guardada con fecha y hora.'
                : 'Anotación actualizada.',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _toggleCompleted(WarehouseNote note) async {
    if (note.id == null) return;
    final nextDone = !note.isCompleted;
    await _db.toggleWarehouseNoteCompleted(
      id: note.id!,
      isCompleted: nextDone,
      completedByUser: _currentActorLabel,
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: nextDone ? AppColors.primary : AppColors.warning,
        content: Text(
          nextDone
              ? 'Anotación marcada como REALIZADA ✓'
              : 'Anotación devuelta a pendientes.',
        ),
      ),
    );
  }

  Future<void> _confirmDelete(WarehouseNote note) async {
    if (!_canEditNote(note)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.warning,
          content: Text(
            'Solo ${note.createdByUser ?? 'el autor'} puede eliminar esta anotación.',
          ),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar anotación'),
        content: Text(
          '¿Seguro que deseas eliminar esta anotación${note.title != null ? ' ("${note.title}")' : ''}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm != true || note.id == null) return;
    try {
      await _db.deleteWarehouseNote(
        note.id!,
        actorUserId: _currentUserId,
        actorUserLabel: _currentActorLabel,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Anotación eliminada.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingNotes = _notes.where((n) => !n.isCompleted).toList();
    final completedNotes = _notes.where((n) => n.isCompleted).toList();
    final autoExpandDone =
        _filter == _NoteFilter.completed || _searchCtrl.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis Notas Generales'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('Nueva nota'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar en mis notas (sin importar tildes)...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchCtrl.clear();
                          _load();
                        },
                      )
                    : null,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Todas'),
                  selected: _filter == _NoteFilter.all,
                  onSelected: (_) {
                    setState(() => _filter = _NoteFilter.all);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Pendientes'),
                  selected: _filter == _NoteFilter.pending,
                  onSelected: (_) {
                    setState(() => _filter = _NoteFilter.pending);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Realizadas ✓'),
                  selected: _filter == _NoteFilter.completed,
                  onSelected: (_) {
                    setState(() => _filter = _NoteFilter.completed);
                    _load();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _notes.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.sticky_note_2_outlined,
                                size: 64,
                                color: AppColors.textSecondary
                                    .withValues(alpha: 0.45),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _searchCtrl.text.trim().isNotEmpty
                                    ? 'No se encontraron notas con ese texto'
                                    : (_filter == _NoteFilter.completed
                                        ? 'No tienes notas marcadas como realizadas'
                                        : (_filter == _NoteFilter.pending
                                            ? 'No tienes notas pendientes'
                                            : 'Aún no tienes anotaciones registradas')),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Tus notas son privadas para tu usuario. Usa "Nueva nota" para anotar recordatorios o pendientes con fecha y hora exacta.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          children: [
                            if (pendingNotes.isNotEmpty) ...[
                              ...pendingNotes.map(
                                (n) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _buildPendingNoteCard(n),
                                ),
                              ),
                            ],
                            if (completedNotes.isNotEmpty) ...[
                              if (pendingNotes.isNotEmpty)
                                const SizedBox(height: 6),
                              _buildCompletedAccordionSection(
                                completedNotes,
                                initiallyExpanded: autoExpandDone,
                              ),
                            ],
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedAccordionSection(
    List<WarehouseNote> completedNotes, {
    required bool initiallyExpanded,
  }) {
    return Card(
      color: AppColors.primaryContainer.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey('done_accordion_${completedNotes.length}_$initiallyExpanded'),
          initiallyExpanded: initiallyExpanded,
          leading: const Icon(
            Icons.check_circle_rounded,
            color: AppColors.primary,
          ),
          title: Text(
            'Notas realizadas (${completedNotes.length})',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              color: AppColors.primary,
            ),
          ),
          subtitle: const Text(
            'Tocar para desplegar u ocultar',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
          children: completedNotes.map(_buildCompletedAccordionItem).toList(),
        ),
      ),
    );
  }

  Widget _buildCompletedAccordionItem(WarehouseNote note) {
    final canEdit = _canEditNote(note);
    final headerText = (note.title != null && note.title!.trim().isNotEmpty)
        ? note.title!.trim()
        : note.content.split('\n').first;

    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          leading: const Icon(
            Icons.task_alt_rounded,
            size: 20,
            color: AppColors.primary,
          ),
          title: Text(
            headerText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              decoration: TextDecoration.lineThrough,
              color: AppColors.textSecondary,
            ),
          ),
          subtitle: Text(
            note.completedAt != null
                ? 'Realizado: ${Formatters.dateTimeDisplay(note.completedAt!)}'
                : 'Creada: ${Formatters.dateTimeDisplay(note.createdAt)}',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                note.content,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Creada: ${Formatters.dateTimeDisplay(note.createdAt)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 34),
                    foregroundColor: AppColors.textSecondary,
                    side: const BorderSide(color: AppColors.border),
                  ),
                  onPressed: () => _toggleCompleted(note),
                  icon: const Icon(Icons.undo_rounded, size: 15),
                  label: const Text('Volver a pendiente'),
                ),
                if (canEdit) ...[
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _openEditor(existing: note),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Editar'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.danger,
                    ),
                    onPressed: () => _confirmDelete(note),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Eliminar'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingNoteCard(WarehouseNote note) {
    final canEdit = _canEditNote(note);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: canEdit ? () => _openEditor(existing: note) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _toggleCompleted(note),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.warningContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.radio_button_unchecked,
                        size: 22,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (note.title != null && note.title!.isNotEmpty)
                          Text(
                            note.title!,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(
                              Icons.schedule,
                              size: 13,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              Formatters.dateTimeDisplay(note.createdAt),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canEdit) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      tooltip: 'Editar mi nota',
                      onPressed: () => _openEditor(existing: note),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: AppColors.danger,
                      ),
                      tooltip: 'Eliminar mi nota',
                      onPressed: () => _confirmDelete(note),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                note.content,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textPrimary,
                ),
              ),
              if (note.updatedAt != null && note.updatedAt!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.infoContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Editada: ${Formatters.dateTimeDisplay(note.updatedAt!)}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.info,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 36),
                    backgroundColor: AppColors.primaryContainer,
                    foregroundColor: AppColors.primary,
                  ),
                  onPressed: () => _toggleCompleted(note),
                  icon: const Icon(Icons.check_circle_outline, size: 17),
                  label: const Text('Marcar realizado'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
