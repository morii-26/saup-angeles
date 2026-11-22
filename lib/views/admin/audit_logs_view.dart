import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/audit/audit_log_entry.dart';
import '/providers/admin/audit_log_provider.dart';
import '/state/admin/audit_log_state.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/audit_log_detail_dialog.dart';
import '/widgets/common/styled_data_table.dart';

/// Hover/long-press explanation for a filter control.
Widget _tip(String message, Widget child) => Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 400),
      child: child,
    );

class AuditLogsView extends ConsumerStatefulWidget {
  const AuditLogsView({super.key});

  @override
  ConsumerState<AuditLogsView> createState() => _AuditLogsViewState();
}

class _AuditLogsViewState extends ConsumerState<AuditLogsView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = ref.watch(auditLogViewModelProvider);
    final vm = ref.read(auditLogViewModelProvider.notifier);
    final stream = ref.watch(auditLogsProvider);
    final page = ref.watch(auditLogPageProvider);
    final names = ref.watch(auditActorNamesProvider);

    // Keep the box in sync when Reset clears the query.
    if (_search.text != f.query) {
      _search.text = f.query;
      _search.selection = TextSelection.collapsed(offset: _search.text.length);
    }

    // Actions offered in the dropdown follow the selected category.
    final actions = [
      for (final a in AuditAction.values)
        if (f.category == null || a.category == f.category) a,
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _tip(
                AuditCategory.describe(null),
                ChoiceChip(
                  label: const Text('All'),
                  selected: f.category == null,
                  onSelected: (_) => vm.setCategory(null),
                ),
              ),
              for (final c in AuditCategory.all)
                _tip(
                  AuditCategory.describe(c),
                  ChoiceChip(
                    label: Text(AuditCategory.label(c)),
                    selected: f.category == c,
                    onSelected: (_) => vm.setCategory(c),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _search,
                    onChanged: vm.setQuery,
                    decoration: InputDecoration(
                      hintText: 'Search actor, target or reference...',
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                _tip(
                  'Show only one kind of event, such as "Login" or '
                  '"PDF exported". The list follows the category chip '
                  'selected above',
                  DropdownButton<String?>(
                    value: f.action,
                    hint: const Text('Action'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('All actions'),
                      ),
                      for (final a in actions)
                        DropdownMenuItem(value: a.code, child: Text(a.label)),
                    ],
                    onChanged: vm.setAction,
                  ),
                ),
                _tip(
                  'Show only records performed by one kind of actor: a '
                  'dispatcher, a super admin, a citizen user or the system',
                  DropdownButton<String?>(
                    value: f.actorType,
                    hint: const Text('Actor type'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('All actors'),
                      ),
                      for (final t in AuditActorType.values)
                        DropdownMenuItem(value: t.value, child: Text(t.value)),
                    ],
                    onChanged: vm.setActorType,
                  ),
                ),
                _tip(
                  'Show only records written by the web/mobile apps '
                  '(client) or by Cloud Functions (server)',
                  DropdownButton<String?>(
                    value: f.source,
                    hint: const Text('Source'),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Any source')),
                      DropdownMenuItem(
                        value: AuditSource.client,
                        child: Text('Client (web / mobile)'),
                      ),
                      DropdownMenuItem(
                        value: AuditSource.server,
                        child: Text('Server (Cloud Functions)'),
                      ),
                    ],
                    onChanged: vm.setSource,
                  ),
                ),
                _tip(
                  'Choose how far back to look. Entries older than 24 hours '
                  'are not shown on this screen',
                  DropdownButton<AuditTimeWindow>(
                    value: f.window,
                    items: [
                      for (final w in AuditTimeWindow.values)
                        DropdownMenuItem(value: w, child: Text(w.label)),
                    ],
                    onChanged: (w) {
                      if (w != null) vm.setWindow(w);
                    },
                  ),
                ),
                _tip(
                  f.hasActiveFilters
                      ? 'Clear the search, category, action, actor, source '
                          'and time-window filters and show the last 24 hours'
                      : 'No filters are applied right now',
                  OutlinedButton.icon(
                    onPressed: f.hasActiveFilters ? vm.clearFilters : null,
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                    label: const Text('Reset Filters'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(Icons.schedule, size: 14, color: AppColors.text3),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Showing activity from the last 24 hours. Older entries '
                  'are hidden from this screen (they are not deleted).',
                  style: TextStyle(fontSize: 12, color: AppColors.text3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Builder(
              builder: (context) {
                if (stream.isLoading && !stream.hasValue) {
                  return const Padding(
                    padding: EdgeInsets.all(52),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                if (stream.hasError && !stream.hasValue) {
                  return Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Could not load audit logs. Check your Firestore '
                      'rules.\n${stream.error}',
                      style: const TextStyle(color: AppColors.error),
                    ),
                  );
                }

                if (page.totalItems == 0) {
                  return const Padding(
                    padding: EdgeInsets.all(52),
                    child: Center(child: Text('No audit entries in this time window match.')),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StyledDataTable(
                        showCheckboxColumn: false,
                        columns: [
                          tableColumn('Time'),
                          tableColumn('Action'),
                          tableColumn('Actor'),
                          tableColumn('Target'),
                          tableColumn('Source'),
                          tableColumn('Auth'),
                          tableColumn(''),
                        ],
                        rows: [
                          for (final e in page.items)
                            DataRow(
                              onSelectChanged: (_) =>
                                  showAuditLogDetailDialog(context, e),
                              cells: [
                                DataCell(Text(formatDateTime(e.createdAt))),
                                DataCell(_ActionChip(entry: e)),
                                DataCell(_ActorCell(entry: e, names: names)),
                                DataCell(_TargetCell(entry: e)),
                                DataCell(_SourceChip(source: e.source)),
                                DataCell(Text(e.authType)),
                                DataCell(
                                  TextButton(
                                    onPressed: () =>
                                        showAuditLogDetailDialog(context, e),
                                    child: const Text('Details'),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    const Divider(height: 1, color: AppColors.border),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Showing ${page.startIndex}-${page.endIndex} of '
                              '${page.totalItems} in the selected window (latest 500)',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.text2,
                              ),
                            ),
                          ),
                          Text(
                            'Page ${page.currentPage + 1} of '
                            '${page.totalPages}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.text2,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: page.hasPrevious ? vm.previous : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: page.hasNext ? vm.next : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

Color _categoryColor(String category) => switch (category) {
      AuditCategory.auth => const Color(0xFF1565C0),
      AuditCategory.report => const Color(0xFFE65100),
      AuditCategory.responder => const Color(0xFF2E7D32),
      AuditCategory.emergencyService => const Color(0xFFC62828),
      AuditCategory.userManagement => const Color(0xFF6A1B9A),
      AuditCategory.system => const Color(0xFF455A64),
      AuditCategory.moderation => const Color(0xFFAD1457),
      AuditCategory.account => const Color(0xFF00695C),
      AuditCategory.consent => const Color(0xFF4527A0),
      _ => AppColors.text2,
    };

class _ActionChip extends StatelessWidget {
  final AuditLogEntry entry;

  const _ActionChip({required this.entry});

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(entry.category);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        entry.actionLabel,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  final String source;

  const _SourceChip({required this.source});

  @override
  Widget build(BuildContext context) {
    final server = source == AuditSource.server;
    final color = server ? const Color(0xFF00796B) : AppColors.text2;

    return Text(
      source.isEmpty ? '-' : source,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }
}

class _ActorCell extends StatelessWidget {
  final AuditLogEntry entry;
  final Map<String, String> names;

  const _ActorCell({required this.entry, required this.names});

  @override
  Widget build(BuildContext context) {
    final name = entry.actorName.isNotEmpty
        ? entry.actorName
        : (names[entry.actorId] ?? '');

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name.isEmpty ? 'Unknown account' : name),
        Text(
          entry.actorType,
          style: const TextStyle(fontSize: 11, color: AppColors.text2),
        ),
      ],
    );
  }
}

class _TargetCell extends StatelessWidget {
  final AuditLogEntry entry;

  const _TargetCell({required this.entry});

  @override
  Widget build(BuildContext context) {
    if (entry.targetId == null) return const Text('-');

    // A report's reference number reads better than its document ID.
    // A user's document ID is their account ID: never shown.
    final isUser = entry.targetType == AuditTargetType.user;
    final label = entry.referenceNumber?.isNotEmpty == true
        ? entry.referenceNumber!
        : isUser
            ? 'User account'
            : entry.targetId!;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Text(
          entry.targetType ?? '',
          style: const TextStyle(fontSize: 11, color: AppColors.text2),
        ),
      ],
    );
  }
}
