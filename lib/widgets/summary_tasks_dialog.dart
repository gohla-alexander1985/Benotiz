import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/app_user.dart';
import '../models/task_item.dart';
import '../services/task_service.dart';
import '../services/text_analysis_engine.dart';
import '../services/user_service.dart';
import 'task_share_dialog.dart';

/// Reusable interactive widget showing:
/// 1) Content-based bullet-point summary (Kurzzusammenfassung in Stichpunkten)
/// 2) Editable task suggestions (ändern, ergänzen, löschen)
/// 3) Direct actions to adopt tasks into the task list and distribute them to users/groups.
class SummaryTasksPanel extends StatefulWidget {
  final ContentSummaryResult summaryResult;
  final String? noteId;
  final String? noteTitle;
  final VoidCallback? onInsertSummaryToNote;
  final Function(List<TaskItem> savedTasks)? onTasksAdopted;
  final bool compact;

  const SummaryTasksPanel({
    super.key,
    required this.summaryResult,
    this.noteId,
    this.noteTitle,
    this.onInsertSummaryToNote,
    this.onTasksAdopted,
    this.compact = false,
  });

  @override
  State<SummaryTasksPanel> createState() => _SummaryTasksPanelState();
}

class _SummaryTasksPanelState extends State<SummaryTasksPanel> {
  late List<SuggestedTaskDraft> _drafts;
  List<AppUser> _users = [];
  List<String> _groups = [];
  bool _isSaving = false;
  List<TaskItem> _adoptedTasks = [];

  @override
  void initState() {
    super.initState();
    _drafts = widget.summaryResult.suggestedTasks
        .map((d) => d.copyWith())
        .toList();
    _loadTeam();
  }

  @override
  void didUpdateWidget(covariant SummaryTasksPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summaryResult != widget.summaryResult) {
      _drafts = widget.summaryResult.suggestedTasks
          .map((d) => d.copyWith())
          .toList();
      _adoptedTasks = [];
    }
  }

  Future<void> _loadTeam() async {
    final users = await UserService.instance.getUsers();
    final groups = await UserService.instance.getAllGroups();
    if (mounted) {
      setState(() {
        _users = users;
        _groups = groups;
      });
    }
  }

  List<SuggestedTaskDraft> get _selectedDrafts =>
      _drafts.where((d) => d.isSelected && d.title.trim().isNotEmpty).toList();

  Future<void> _editOrAddDraft({SuggestedTaskDraft? existing, int? index}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    String priority = existing?.priority ?? 'medium';
    DateTime? dueDate = existing?.dueDate;
    String? assignedTo = existing?.assignedTo;
    String? assignedGroup = existing?.assignedGroup;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dateFmt = DateFormat('dd.MM.yyyy');
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(
                    existing == null ? Icons.add_task_rounded : Icons.edit_note_rounded,
                    color: const Color(0xFF1565C0),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      existing == null ? 'Aufgabe ergänzen' : 'Aufgabenvorschlag bearbeiten',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: titleCtrl,
                        autofocus: true,
                        decoration: InputDecoration(
                          labelText: 'Aufgabentitel *',
                          hintText: 'z.B. Angebot bis Freitag prüfen',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: descCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'Details / Beschreibung (optional)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Priorität:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Niedrig'),
                            selected: priority == 'low',
                            onSelected: (_) => setDialogState(() => priority = 'low'),
                          ),
                          ChoiceChip(
                            label: const Text('Mittel'),
                            selected: priority == 'medium',
                            onSelected: (_) => setDialogState(() => priority = 'medium'),
                          ),
                          ChoiceChip(
                            label: const Text('Hoch'),
                            selected: priority == 'high',
                            selectedColor: Colors.red.shade100,
                            onSelected: (_) => setDialogState(() => priority = 'high'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: dueDate ?? now.add(const Duration(days: 1)),
                            firstDate: now.subtract(const Duration(days: 1)),
                            lastDate: now.add(const Duration(days: 365 * 3)),
                          );
                          if (picked != null) {
                            setDialogState(() => dueDate = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_today_rounded, size: 17, color: Color(0xFF1565C0)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  dueDate != null
                                      ? 'Fällig am: ${dateFmt.format(dueDate!)}'
                                      : 'Fälligkeitsdatum wählen (optional)',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              if (dueDate != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () => setDialogState(() => dueDate = null),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_users.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          isExpanded: true,
                          initialValue: _users.any((u) => u.fullName == assignedTo) ? assignedTo : null,
                          decoration: InputDecoration(
                            labelText: 'Benutzer zuweisen (optional)',
                            prefixIcon: const Icon(Icons.person_outline_rounded, size: 19),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Nicht zugewiesen', overflow: TextOverflow.ellipsis),
                            ),
                            ..._users.map(
                              (u) => DropdownMenuItem<String?>(
                                value: u.fullName,
                                child: Text(
                                  '${u.fullName}${u.position.isNotEmpty ? " (${u.position})" : ""}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (val) => setDialogState(() => assignedTo = val),
                        ),
                      ],
                      if (_groups.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          isExpanded: true,
                          initialValue: _groups.contains(assignedGroup) ? assignedGroup : null,
                          decoration: InputDecoration(
                            labelText: 'Gruppe zuweisen (optional)',
                            prefixIcon: const Icon(Icons.group_outlined, size: 19),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Keine Gruppe', overflow: TextOverflow.ellipsis),
                            ),
                            ..._groups.map(
                              (g) => DropdownMenuItem<String?>(
                                value: g,
                                child: Text(g, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ],
                          onChanged: (val) => setDialogState(() => assignedGroup = val),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Abbrechen'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1565C0),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(existing == null ? 'Hinzufügen' : 'Speichern'),
                  onPressed: () {
                    if (titleCtrl.text.trim().isEmpty) return;
                    Navigator.pop(ctx, true);
                  },
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true && mounted) {
      setState(() {
        if (existing != null && index != null) {
          _drafts[index] = existing.copyWith(
            title: titleCtrl.text.trim(),
            description: descCtrl.text.trim(),
            priority: priority,
            dueDate: dueDate,
            clearDueDate: dueDate == null,
            assignedTo: assignedTo,
            clearAssignedTo: assignedTo == null,
            assignedGroup: assignedGroup,
            clearAssignedGroup: assignedGroup == null,
          );
        } else {
          _drafts.add(SuggestedTaskDraft(
            title: titleCtrl.text.trim(),
            description: descCtrl.text.trim(),
            priority: priority,
            dueDate: dueDate,
            assignedTo: assignedTo,
            assignedGroup: assignedGroup,
            isSelected: true,
          ));
        }
        // Reset adopted marker when user edits suggestions
        _adoptedTasks = [];
      });
    }
  }

  void _deleteDraft(int index) {
    setState(() {
      _drafts.removeAt(index);
      _adoptedTasks = [];
    });
  }

  Future<List<TaskItem>> _adoptSelectedTasks({bool showFeedback = true}) async {
    final selected = _selectedDrafts;
    if (selected.isEmpty) return [];

    // Avoid duplicate creation if already saved without edits
    if (_adoptedTasks.isNotEmpty) {
      return _adoptedTasks;
    }

    setState(() => _isSaving = true);
    String? creatorName;
    try {
      final user = await UserService.instance.getCurrentUser();
      creatorName = user.fullName;
    } catch (_) {
      creatorName = await TaskService.instance.getUserName();
    }

    final createdTasks = selected.map((draft) {
      return TaskItem.create(
        title: draft.title.trim(),
        description: draft.description.trim(),
        priority: draft.priority,
        dueDate: draft.dueDate,
        reminderDateTime: draft.dueDate?.subtract(const Duration(hours: 2)),
        assignedTo: draft.assignedTo,
        assignedGroup: draft.assignedGroup,
        creatorName: creatorName,
        linkedNoteId: widget.noteId,
        linkedNoteTitle: (widget.noteTitle != null && widget.noteTitle!.trim().isNotEmpty)
            ? widget.noteTitle!.trim()
            : 'Notiz',
      );
    }).toList();

    await TaskService.instance.addTasks(createdTasks);
    widget.onTasksAdopted?.call(createdTasks);

    if (mounted) {
      setState(() {
        _isSaving = false;
        _adoptedTasks = createdTasks;
      });
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ ${createdTasks.length} Aufgabe(n) in deine Aufgabenliste übernommen!'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
    return createdTasks;
  }

  Future<void> _adoptAndDistribute() async {
    final savedTasks = await _adoptSelectedTasks(showFeedback: false);
    if (savedTasks.isEmpty || !mounted) return;

    if (savedTasks.length == 1) {
      await showDialog(
        context: context,
        builder: (_) => TaskShareDialog(task: savedTasks.first),
      );
    } else {
      await showDialog(
        context: context,
        builder: (_) => DistributeTasksDialog(
          tasks: savedTasks,
          noteTitle: widget.noteTitle,
        ),
      );
    }
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'high':
        return Colors.red.shade600;
      case 'low':
        return Colors.green.shade600;
      default:
        return Colors.orange.shade700;
    }
  }

  String _priorityLabel(String priority) {
    switch (priority) {
      case 'high':
        return 'Hoch';
      case 'low':
        return 'Niedrig';
      default:
        return 'Mittel';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final selectedCount = _selectedDrafts.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. INHALTLICHE KURZZUSAMMENFASSUNG IN STICHPUNKTEN
        Row(
          children: [
            Icon(
              Icons.summarize_rounded,
              size: 16,
              color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'KURZZUSAMMENFASSUNG (STICHPUNKTE):',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                ),
              ),
            ),
            if (widget.onInsertSummaryToNote != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                ),
                onPressed: widget.onInsertSummaryToNote,
                icon: const Icon(Icons.note_add_outlined, size: 15),
                label: const Text('In Notiz', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF10284A) : const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF1565C0).withValues(alpha: isDark ? 0.45 : 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.summaryResult.bulletPoints.isEmpty)
                Text(
                  'Keine inhaltlichen Stichpunkte erkannt.',
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                  ),
                )
              else
                ...widget.summaryResult.bulletPoints.map(
                  (bullet) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            bullet,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (widget.summaryResult.keywords.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: widget.summaryResult.keywords.map((kw) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E3A66) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF1565C0).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        '#$kw',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. BEARBEITBARE AUFGABENVORSCHLÄGE
        Row(
          children: [
            Icon(
              Icons.task_alt_rounded,
              size: 16,
              color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'AUFGABENVORSCHLÄGE ($selectedCount ausgewählt):',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
                ),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              ),
              onPressed: () => _editOrAddDraft(),
              icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
              label: const Text('Ergänzen', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 6),

        if (_drafts.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF182647) : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? const Color(0xFF283B63) : Colors.grey.shade300),
            ),
            child: Column(
              children: [
                Text(
                  'Keine Aufgabenvorschläge in der Liste.',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () => _editOrAddDraft(),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Aufgabe manuell ergänzen'),
                ),
              ],
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.compact ? 220 : 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _drafts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (ctx, idx) {
                final draft = _drafts[idx];
                final prioColor = _priorityColor(draft.priority);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF182647) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: draft.isSelected
                          ? (isDark ? const Color(0xFF3B82F6) : const Color(0xFF90CAF9))
                          : (isDark ? const Color(0xFF283B63) : Colors.grey.shade300),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: draft.isSelected,
                        visualDensity: VisualDensity.compact,
                        onChanged: (val) {
                          setState(() {
                            draft.isSelected = val ?? false;
                            _adoptedTasks = [];
                          });
                        },
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => _editOrAddDraft(existing: draft, index: idx),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  draft.title,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: draft.isSelected ? null : TextDecoration.lineThrough,
                                    color: draft.isSelected
                                        ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                        : Colors.grey,
                                  ),
                                ),
                                if (draft.description.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    draft.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: prioColor.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        _priorityLabel(draft.priority),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: prioColor,
                                        ),
                                      ),
                                    ),
                                    if (draft.dueDate != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF1565C0).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '📅 ${dateFmt.format(draft.dueDate!)}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                                          ),
                                        ),
                                      ),
                                    if (draft.assignedTo != null && draft.assignedTo!.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.purple.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '👤 ${draft.assignedTo}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? Colors.purple.shade200 : Colors.purple.shade800,
                                          ),
                                        ),
                                      ),
                                    if (draft.assignedGroup != null && draft.assignedGroup!.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.teal.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '👥 ${draft.assignedGroup}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? Colors.teal.shade200 : Colors.teal.shade800,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Aufgabe ändern',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _editOrAddDraft(existing: draft, index: idx),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red.shade400),
                        tooltip: 'Vorschlag löschen',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteDraft(idx),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

        const SizedBox(height: 10),

        // 3. AKTIONEN: IN AUFGABENLISTE ÜBERNEHMEN & VERTEILEN
        if (_adoptedTasks.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF132E1B) : const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF2E7D32).withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_adoptedTasks.length} Aufgabe(n) in deiner Aufgabenliste gespeichert.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? const Color(0xFF81C784) : const Color(0xFF1B5E20),
                    ),
                  ),
                ),
              ],
            ),
          ),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: (selectedCount == 0 || _isSaving)
                  ? null
                  : () => _adoptSelectedTasks(showFeedback: true),
              icon: _isSaving
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.playlist_add_check_rounded, size: 18),
              label: Text(
                'In Aufgabenliste übernehmen ($selectedCount)',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                side: BorderSide(color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: (selectedCount == 0 || _isSaving) ? null : _adoptAndDistribute,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: const Text(
                'Übernehmen & Verteilen',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Modal dialog presenting the content-based bullet-point summary and editable/distributable tasks.
class SummaryTasksDialog extends StatelessWidget {
  final String title;
  final ContentSummaryResult summaryResult;
  final String? noteId;
  final String? noteTitle;
  final Function(String formattedSummary)? onInsertSummary;

  const SummaryTasksDialog({
    super.key,
    this.title = 'Zusammenfassung & Aufgabenvorschläge',
    required this.summaryResult,
    this.noteId,
    this.noteTitle,
    this.onInsertSummary,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F2FD),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF1565C0), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: SummaryTasksPanel(
                    summaryResult: summaryResult,
                    noteId: noteId,
                    noteTitle: noteTitle,
                    onInsertSummaryToNote: onInsertSummary != null
                        ? () {
                            onInsertSummary!(summaryResult.formattedMarkdown);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('📌 Kurzzusammenfassung in die Notiz eingefügt!'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onInsertSummary != null)
                    TextButton.icon(
                      onPressed: () {
                        onInsertSummary!(summaryResult.formattedMarkdown);
                        Navigator.pop(context);
                      },
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: const Text('Zusammenfassung einfügen'),
                    ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Fertig'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog for assigning and distributing multiple tasks to selected users and/or groups.
class DistributeTasksDialog extends StatefulWidget {
  final List<TaskItem> tasks;
  final String? noteTitle;

  const DistributeTasksDialog({
    super.key,
    required this.tasks,
    this.noteTitle,
  });

  @override
  State<DistributeTasksDialog> createState() => _DistributeTasksDialogState();
}

class _DistributeTasksDialogState extends State<DistributeTasksDialog> {
  List<AppUser> _users = [];
  List<String> _groups = [];
  final Set<String> _selectedUserIds = {};
  final Set<String> _selectedGroups = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTeam();
  }

  Future<void> _loadTeam() async {
    final users = await UserService.instance.getUsers();
    final groups = await UserService.instance.getAllGroups();
    if (mounted) {
      setState(() {
        _users = users;
        _groups = groups;
        _isLoading = false;
      });
    }
  }

  List<AppUser> get _resolvedRecipients {
    final byId = <String, AppUser>{};
    for (final u in _users) {
      if (_selectedUserIds.contains(u.id)) {
        byId[u.id] = u;
      }
      if (u.groups.any((g) => _selectedGroups.contains(g))) {
        byId[u.id] = u;
      }
    }
    return byId.values.toList();
  }

  Future<List<TaskItem>> _applyAssignmentsAndPersist() async {
    final selectedUsers = _users.where((u) => _selectedUserIds.contains(u.id)).toList();
    final assignedUserStr = selectedUsers.isNotEmpty
        ? selectedUsers.map((u) => u.fullName).join(', ')
        : null;
    final assignedGroupStr = _selectedGroups.isNotEmpty
        ? _selectedGroups.join(', ')
        : null;

    final updatedList = <TaskItem>[];
    for (final task in widget.tasks) {
      final updated = task.copyWith(
        assignedTo: assignedUserStr ?? task.assignedTo,
        assignedGroup: assignedGroupStr ?? task.assignedGroup,
        updatedAt: DateTime.now(),
      );
      await TaskService.instance.saveOrUpdateTask(updated);
      updatedList.add(updated);
    }
    return updatedList;
  }

  String _formatBatchShareText(List<TaskItem> tasks) {
    final buffer = StringBuffer();
    final title = widget.noteTitle != null && widget.noteTitle!.isNotEmpty
        ? '"${widget.noteTitle}"'
        : 'BEnotiz';
    buffer.writeln('📌 ${tasks.length} Aufgaben aus $title:');
    if (_selectedGroups.isNotEmpty) {
      buffer.writeln('👥 Gruppe(n): ${_selectedGroups.join(", ")}');
    }
    if (_resolvedRecipients.isNotEmpty) {
      buffer.writeln('👤 Empfänger: ${_resolvedRecipients.map((u) => u.fullName).join(", ")}');
    }
    buffer.writeln();
    for (int i = 0; i < tasks.length; i++) {
      final t = tasks[i];
      final due = t.dueDate != null
          ? ' (Fällig: ${t.dueDate!.day}.${t.dueDate!.month}.${t.dueDate!.year})'
          : '';
      final link = TaskService.instance.generateTaskShareLink(t);
      buffer.writeln('${i + 1}. ${t.title}$due');
      if (t.description.isNotEmpty) {
        buffer.writeln('   ${t.description}');
      }
      buffer.writeln('   👉 Öffnen: $link');
      buffer.writeln();
    }
    return buffer.toString().trim();
  }

  Future<void> _sendViaEmail() async {
    final tasks = await _applyAssignmentsAndPersist();
    final recipients = _resolvedRecipients
        .map((u) => u.email.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .join(',');
    final body = _formatBatchShareText(tasks);
    final subject = 'Neue Aufgaben (${tasks.length}) aus BEnotiz';
    final uri = Uri(
      scheme: 'mailto',
      path: recipients,
      queryParameters: {'subject': subject, 'body': body},
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('📧 ${tasks.length} Aufgabe(n) zugewiesen & E-Mail vorbereitet!')),
      );
    }
  }

  Future<void> _sendViaWhatsApp() async {
    final tasks = await _applyAssignmentsAndPersist();
    final text = _formatBatchShareText(tasks);
    final waUrl = Uri.parse('https://api.whatsapp.com/send?text=${Uri.encodeComponent(text)}');
    try {
      await launchUrl(waUrl, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _copyToClipboard() async {
    final tasks = await _applyAssignmentsAndPersist();
    final text = _formatBatchShareText(tasks);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('📋 ${tasks.length} Aufgabe(n) & Direkt-Links kopiert!')),
      );
    }
  }

  Future<void> _shareSystem() async {
    final tasks = await _applyAssignmentsAndPersist();
    final text = _formatBatchShareText(tasks);
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Aufgaben aus BEnotiz (${tasks.length})',
      ),
    );
    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _assignOnly() async {
    final tasks = await _applyAssignmentsAndPersist();
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('✅ ${tasks.length} Aufgabe(n) erfolgreich zugewiesen!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF162A48) : const Color(0xFFE3F2FD),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.send_rounded, color: Color(0xFF1565C0), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${widget.tasks.length} Aufgaben verteilen',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                          ),
                          Text(
                            'Benutzer oder Gruppen auswählen & versenden',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_isLoading)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else ...[
                  if (_groups.isNotEmpty) ...[
                    const Text(
                      'GRUPPEN AUSWÄHLEN:',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _groups.map((group) {
                        final selected = _selectedGroups.contains(group);
                        return FilterChip(
                          avatar: const Icon(Icons.group_rounded, size: 15),
                          label: Text(group, style: const TextStyle(fontSize: 12)),
                          selected: selected,
                          onSelected: (val) {
                            setState(() {
                              if (val) {
                                _selectedGroups.add(group);
                              } else {
                                _selectedGroups.remove(group);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_users.isNotEmpty) ...[
                    const Text(
                      'BENUTZER AUSWÄHLEN:',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _users.map((user) {
                        final selected = _selectedUserIds.contains(user.id);
                        return FilterChip(
                          avatar: CircleAvatar(
                            radius: 10,
                            backgroundColor: Color(user.colorValue),
                            foregroundColor: Colors.white,
                            child: Text(user.initials, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
                          ),
                          label: Text(user.fullName, style: const TextStyle(fontSize: 12)),
                          selected: selected,
                          onSelected: (val) {
                            setState(() {
                              if (val) {
                                _selectedUserIds.add(user.id);
                              } else {
                                _selectedUserIds.remove(user.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Divider(),
                  ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE3F2FD),
                      child: Icon(Icons.email_outlined, color: Color(0xFF1565C0), size: 20),
                    ),
                    title: const Text('Per E-Mail verteilen', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      _resolvedRecipients.isNotEmpty
                          ? 'An: ${_resolvedRecipients.map((u) => u.fullName).join(", ")}'
                          : 'Öffnet E-Mail-Programm mit allen Aufgaben-Links',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: _sendViaEmail,
                  ),
                  ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE8F5E9),
                      child: Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF2E7D32), size: 20),
                    ),
                    title: const Text('Per WhatsApp verteilen', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Sendet Aufgabenliste inkl. Direkt-Links', style: TextStyle(fontSize: 11.5)),
                    onTap: _sendViaWhatsApp,
                  ),
                  ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFFF3E0),
                      child: Icon(Icons.copy_rounded, color: Color(0xFFE65100), size: 20),
                    ),
                    title: const Text('Aufgaben & Links kopieren', style: TextStyle(fontWeight: FontWeight.w600)),
                    onTap: _copyToClipboard,
                  ),
                  ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFF3E5F5),
                      child: Icon(Icons.share_outlined, color: Color(0xFF7B1FA2), size: 20),
                    ),
                    title: const Text('Über weitere Apps teilen', style: TextStyle(fontWeight: FontWeight.w600)),
                    onTap: _shareSystem,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Schließen'),
                      ),
                      if (_selectedUserIds.isNotEmpty || _selectedGroups.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1565C0),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Nur zuweisen'),
                          onPressed: _assignOnly,
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
