import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_language.dart';
import 'sas4_design.dart';
import 'sas4_manager_actions.dart';
import 'section_access.dart';

class Sas4Managers extends StatefulWidget {
  const Sas4Managers({super.key, required this.api});
  final Api api;

  @override
  State<Sas4Managers> createState() => _Sas4ManagersState();
}

class _Sas4ManagersState extends State<Sas4Managers> with LanguageRebuild {
  final search = TextEditingController();
  Timer? debounce;
  int requestVersion = 0, requestedPage = 1;
  Map<String, dynamic>? result;
  String? error;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load({int page = 1}) async {
    debounce?.cancel();
    final version = ++requestVersion;
    setState(() {
      requestedPage = page;
      busy = true;
      error = null;
      result = null;
    });
    final query = Uri(
      queryParameters: {
        'page': '$page',
        'count': '25',
        'search': search.text.trim(),
      },
    ).query;
    try {
      final data = await widget.api.request(
        '/integrations/sas4/managers?$query',
      );
      if (!mounted || version != requestVersion) return;
      setState(() {
        result = Map<String, dynamic>.from(data);
        busy = false;
      });
    } catch (e) {
      if (!mounted || version != requestVersion) return;
      setState(() {
        error = e.toString();
        busy = false;
      });
    }
  }

  void searchChanged(String _) {
    debounce?.cancel();
    requestVersion++;
    setState(() {
      requestedPage = 1;
      busy = true;
      result = null;
      error = null;
    });
    debounce = Timer(const Duration(milliseconds: 400), load);
  }

  String display(dynamic value) =>
      value == null || value.toString().isEmpty ? '—' : value.toString();

  bool allowed(String action) =>
      result?['actions']?[action] == true &&
      widget.api.user != null &&
      (action == 'delete'
          ? canDeleteSection(widget.api.user!, 'isp_card')
          : canEditSection(widget.api.user!, 'isp_card'));

  Future<void> act(String action, [Map<String, dynamic>? row]) async {
    if (!allowed(action)) return;
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Sas4Theme(
        child: Sas4ManagerActionDialog(
          api: widget.api,
          action: action,
          managerId: row?['id'] as int?,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: AppText('Manager action completed.')),
    );
    await load(
      page: ['create', 'delete'].contains(action)
          ? 1
          : result?['page'] as int? ?? 1,
    );
  }

  Widget actions(Map<String, dynamic> row) {
    final choices = managerActionLabels.keys
        .where(
          (action) =>
              action != 'create' &&
              allowed(action) &&
              !(action == 'enable' && row['enabled'] == true) &&
              !(action == 'disable' && row['enabled'] == false),
        )
        .toList();
    if (choices.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      key: ValueKey('manager-actions-${row['id']}'),
      tooltip: tr('Manager actions'),
      onSelected: (action) => act(action, row),
      itemBuilder: (_) => [
        for (final action in choices)
          PopupMenuItem(
            value: action,
            child: AppText(managerActionLabels[action]!),
          ),
      ],
      icon: const Icon(Icons.more_horiz),
    );
  }

  Widget status(Map<String, dynamic> row) => Sas4StatusBadge(
    label: tr(switch (row['enabled']) {
      true => 'Enabled',
      false => 'Disabled',
      _ => 'Unknown',
    }),
    color: switch (row['enabled']) {
      true => const Color(0xff087f5b),
      false => const Color(0xffbb253e),
      _ => Sas4Style.muted,
    },
  );

  void details(Map<String, dynamic> row) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(display(row['username'])),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: status(row),
              ),
              const SizedBox(height: 16),
              for (final (label, key) in const [
                ('Name', 'name'),
                ('Role', 'role'),
                ('Parent manager', 'parent'),
                ('Balance', 'balance'),
                ('Loan balance', 'loan_balance'),
                ('Users', 'users_count'),
                ('Phone', 'phone'),
                ('City', 'city'),
                ('Group', 'group'),
                ('Site', 'site'),
                ('Reward points', 'reward_points'),
                ('Created', 'created_at'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        label,
                        style: const TextStyle(
                          color: Sas4Style.muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(display(row[key])),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Close'),
          ),
        ],
      ),
    );
  }

  Widget mobileCard(Map<String, dynamic> row) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      border: Border.all(color: Sas4Style.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              display(row['username']),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            status(row),
          ],
        ),
        if (row['name'] != null && row['name'] != '') ...[
          const SizedBox(height: 6),
          Text(display(row['name'])),
        ],
        const SizedBox(height: 12),
        for (final (label, key) in const [
          ('Role', 'role'),
          ('Parent manager', 'parent'),
          ('Users', 'users_count'),
          ('Balance', 'balance'),
          ('Loan balance', 'loan_balance'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${tr(label)}: ${display(row[key])}'),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => details(row),
                icon: const Icon(Icons.info_outline, size: 18),
                label: const AppText('View details'),
              ),
              actions(row),
            ],
          ),
        ),
      ],
    ),
  );

  Widget table(List<Map<String, dynamic>> rows) => Sas4Table(
    child: DataTable(
      columnSpacing: 24,
      columns: [
        if (managerActionLabels.keys.any((a) => a != 'create' && allowed(a)))
          const DataColumn(label: AppText('Actions')),
        for (final label in const [
          'Username',
          'Name',
          'Status',
          'Role',
          'Parent manager',
          'Users',
          'Balance',
          'Loan balance',
        ])
          DataColumn(label: AppText(label)),
      ],
      rows: [
        for (final row in rows)
          DataRow(
            cells: [
              if (managerActionLabels.keys.any(
                (a) => a != 'create' && allowed(a),
              ))
                DataCell(actions(row)),
              DataCell(
                TextButton(
                  onPressed: () => details(row),
                  child: Text(display(row['username'])),
                ),
              ),
              DataCell(Text(display(row['name']))),
              DataCell(status(row)),
              for (final key in [
                'role',
                'parent',
                'users_count',
                'balance',
                'loan_balance',
              ])
                DataCell(Text(display(row[key]))),
            ],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = (result?['managers'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final page = result?['page'] as int? ?? requestedPage;
    final lastPage = result?['last_page'] as int? ?? 1;
    return Sas4Page(
      title: 'Managers',
      subtitle: 'Live managers from your AirLink connection.',
      icon: Icons.supervisor_account_outlined,
      summary: result == null ? null : '${result!['total']} ${tr('managers')}',
      actions: [
        if (allowed('create'))
          IconButton(
            tooltip: tr('Add manager'),
            onPressed: () => act('create'),
            icon: const Icon(Icons.person_add_alt),
          ),
        IconButton(
          tooltip: tr('Refresh managers'),
          onPressed: busy ? null : () => load(page: page),
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('isp-manager-search'),
            controller: search,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: tr('Search managers'),
              prefixIcon: const Icon(Icons.search),
              counterText: '',
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('Clear search'),
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        search.clear();
                        load();
                      },
                    ),
            ),
            onChanged: searchChanged,
            onSubmitted: (_) => load(),
          ),
          const SizedBox(height: 16),
          if (busy) const LinearProgressIndicator(),
          if (error != null) ...[
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => load(page: requestedPage),
                icon: const Icon(Icons.refresh),
                label: const AppText('Retry'),
              ),
            ),
          ],
          if (result != null) ...[
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: AppText(
                  search.text.trim().isEmpty
                      ? 'No managers available.'
                      : 'No managers match your search.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth < 800
                    ? Column(children: rows.map(mobileCard).toList())
                    : table(rows),
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.end,
              children: [
                Text('${tr('Page')} $page ${tr('of')} $lastPage'),
                OutlinedButton(
                  onPressed: page > 1 ? () => load(page: page - 1) : null,
                  child: const AppText('Previous'),
                ),
                OutlinedButton(
                  onPressed: page < lastPage
                      ? () => load(page: page + 1)
                      : null,
                  child: const AppText('Next'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
