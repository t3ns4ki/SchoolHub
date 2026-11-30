import 'package:material_ui/material_ui.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../data/desktop.dart';
import 'shared.dart';
import 'motion.dart';
import 'glass.dart';

class TasksPage extends StatefulWidget {
  final AppStore store;
  const TasksPage({super.key, required this.store});
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  String subject = '', status = 'pending';
  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final tasks = s.tasks
        .where(
          (t) =>
              (subject.isEmpty || subject == t.subject) &&
              (status == 'all' || s.isDone(t.id) == (status == 'done')),
        )
        .toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('add-task'),
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: Text(s.t('addTask')),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: tasks.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 20),
                PageHeading(s.t('tasks'), subtitle: s.t('notificationHint')),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: subject,
                        decoration: InputDecoration(labelText: s.t('tasks')),
                        items: [
                          DropdownMenuItem(value: '', child: Text(s.t('all'))),
                          ...?s.diary?.subjects.map(
                            (sub) => DropdownMenuItem(
                              value: sub.id,
                              child: Text(
                                sub.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => subject = v!),
                      ),
                    ),
                    LayoutBuilder(
                      builder: (context, box) => box.maxWidth >= 500
                          ? SegmentedButton<String>(
                              segments: [
                                for (final key in ['pending', 'done', 'all'])
                                  ButtonSegment(
                                    value: key,
                                    label: Text(s.t(key)),
                                  ),
                              ],
                              selected: {status},
                              onSelectionChanged: (value) =>
                                  setState(() => status = value.single),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final key in ['pending', 'done', 'all'])
                                  ChoiceChip(
                                    label: Text(s.t(key)),
                                    selected: status == key,
                                    onSelected: (_) =>
                                        setState(() => status = key),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                if (tasks.isEmpty) EmptyState(s.t('noTasks')),
              ],
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassSurface(
              key: ValueKey('task-surface-${tasks[i - 1].id}'),
              content: true,
              child: Card(
                color: GlassTheme.of(context).enabled
                    ? Colors.transparent
                    : null,
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: TaskTile(task: tasks[i - 1], store: s),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final s = widget.store;
    final title = TextEditingController();
    String subject = '';
    DateTime due = DateUtils.dateOnly(
      DateTime.now(),
    ).add(const Duration(days: 1, hours: 18));
    final route = DialogRoute<Task>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(s.t('addTask')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('task-title'),
                    controller: title,
                    maxLength: 1000,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: s.t('title')),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: '',
                    decoration: InputDecoration(labelText: s.t('personal')),
                    items: [
                      DropdownMenuItem(value: '', child: Text(s.t('personal'))),
                      ...?s.diary?.subjects.map(
                        (sub) => DropdownMenuItem(
                          value: sub.id,
                          child: Text(sub.name),
                        ),
                      ),
                    ],
                    onChanged: (v) => subject = v!,
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.t('due')),
                    subtitle: Text('${dateLabel(due, s)} · ${timeLabel(due)}'),
                    trailing: const Icon(Icons.edit_calendar_outlined),
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: due,
                        firstDate: DateTime.now().subtract(
                          const Duration(days: 365),
                        ),
                        lastDate: DateTime(2100),
                      );
                      if (date == null || !context.mounted) {
                        return;
                      }
                      final time = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.fromDateTime(due),
                      );
                      if (time != null) {
                        setState(
                          () => due = DateTime(
                            date.year,
                            date.month,
                            date.day,
                            time.hour,
                            time.minute,
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.t('cancel')),
            ),
            FilledButton(
              key: const ValueKey('save-task'),
              onPressed: title.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      Task(
                        'personal-${DateTime.now().microsecondsSinceEpoch}',
                        subject,
                        title.text.trim(),
                        due,
                        personal: true,
                      ),
                    ),
              child: Text(s.t('add')),
            ),
          ],
        ),
      ),
    );
    final result = await Navigator.of(context).push(route);
    await route.completed;
    title.dispose();
    if (result != null && context.mounted) {
      await userAction(context, s, () => s.updateTask(result));
    }
  }
}

class TaskTile extends StatelessWidget {
  final Task task;
  final AppStore store;
  const TaskTile({super.key, required this.task, required this.store});
  @override
  Widget build(BuildContext context) {
    final done = store.isDone(task.id);
    final subject = task.subject.isEmpty
        ? store.t('personal')
        : store.diary?.subject(task.subject).name ?? task.subject;
    final overdue = !done && task.due.isBefore(DateTime.now());
    return MotionItem(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Checkbox(
          value: done,
          onChanged: (v) =>
              userAction(context, store, () => store.updateTask(task, done: v)),
        ),
        title: Text(
          task.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            decoration: done ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (task.subject.isNotEmpty && store.diary != null) ...[
                    SubjectDot(store.diary!.subject(task.subject), size: 24),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${dateLabel(task.due, store)} ${timeLabel(task.due)}${task.personal ? ' · ${store.t('personal')}' : ''}',
                style: TextStyle(
                  color: overdue ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _details(context),
      ),
    );
  }

  Future<void> _details(BuildContext context) async {
    final note = TextEditingController(text: store.note(task.id));
    final route = DialogRoute<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(task.title),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${store.t('due')}: ${dateLabel(task.due, store)} · ${timeLabel(task.due)}',
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: note,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 10000,
                  decoration: InputDecoration(labelText: store.t('notes')),
                ),
                if (task.attachments.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(store.t('attachments')),
                  for (final url in task.attachments)
                    TextButton.icon(
                      onPressed: () =>
                          userAction(context, store, () => Desktop.open(url)),
                      icon: const Icon(Icons.open_in_new),
                      label: Text(Uri.parse(url).host),
                    ),
                ],
                if (!task.personal) ...[
                  const SizedBox(height: 12),
                  Text(
                    store.t('readOnly'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (task.personal)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: Text(store.t('delete')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(store.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(store.t('save')),
          ),
        ],
      ),
    );
    final result = await Navigator.of(context).push(route);
    await route.completed;
    final value = note.text;
    note.dispose();
    if (context.mounted) {
      if (result == 'save') {
        await userAction(
          context,
          store,
          () => store.updateTask(task, note: value),
        );
      }
      if (result == 'delete' && context.mounted) {
        await userAction(context, store, () => store.deleteTask(task));
      }
    }
  }
}
