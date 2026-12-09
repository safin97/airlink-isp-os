import 'sas4_design.dart';
import 'app_language.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'api.dart';
import 'section_access.dart';
import 'sas4_user_details.dart';
import 'sas4_recharge.dart';
import 'sas4_export.dart';

class Sas4Clients extends StatefulWidget {
  final Api api;
  final bool showDashboard;
  final bool showOnline;
  const Sas4Clients({
    super.key,
    required this.api,
    this.showDashboard = true,
    this.showOnline = false,
  });
  @override
  State<Sas4Clients> createState() => _Sas4ClientsState();
}

class _Sas4ClientsState extends State<Sas4Clients> with LanguageRebuild {
  final search = TextEditingController();
  Timer? refreshTimer;
  bool busy = true;
  bool backgroundFetching = false;
  bool checkingConnection = false;
  bool viewingUser = false;
  int requestVersion = 0;
  bool configured = false;
  String? error;
  Map<String, dynamic>? result;
  Map<String, dynamic>? dashboard;
  bool viewingDashboard = true;
  bool onlineOnly = false;
  int usersPerPage = 10;
  String currentSearch = '';
  bool get canConnect =>
      widget.api.user?['role'] == 'owner' ||
      usesSectionPermissions(widget.api.user ?? {});

  @override
  void initState() {
    super.initState();
    viewingDashboard = widget.showDashboard;
    onlineOnly = widget.showOnline;
    if (canConnect) {
      loadConnection();
      refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!busy && !backgroundFetching && !viewingUser) {
          if (!configured) {
            loadConnection();
            return;
          }
          fetch(
            page: viewingDashboard ? 1 : result?['page'] as int? ?? 1,
            quiet: true,
          );
        }
      });
    } else {
      busy = false;
    }
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> loadConnection() async {
    if (checkingConnection) return;
    checkingConnection = true;
    try {
      final data = await widget.api.request('/integrations/sas4');
      if (!mounted) return;
      setState(() {
        configured = data['configured'] == true;
      });
      if (configured) await fetch();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      checkingConnection = false;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fetch({
    int page = 1,
    bool newSearch = false,
    bool quiet = false,
  }) async {
    if (quiet && (busy || backgroundFetching)) return;
    final version = ++requestVersion;
    if (quiet) {
      backgroundFetching = true;
    } else {
      setState(() {
        busy = true;
        error = null;
      });
    }
    if (newSearch) currentSearch = search.text.trim();
    try {
      final path = viewingDashboard
          ? '/integrations/sas4/dashboard'
          : '/integrations/sas4/${onlineOnly ? 'online' : 'clients'}?page=$page&search=${Uri.encodeQueryComponent(currentSearch)}${onlineOnly ? '&count=$usersPerPage' : ''}';
      final data = Map<String, dynamic>.from(await widget.api.request(path));
      if (!mounted || version != requestVersion) return;
      final previous = viewingDashboard ? dashboard : result;
      // Fetch timestamps alone should not redraw the displayed data.
      final comparable = Map<String, dynamic>.from(data)..remove('fetched_at');
      final old = previous == null
          ? null
          : (Map<String, dynamic>.from(previous)..remove('fetched_at'));
      if (!quiet ||
          error != null ||
          jsonEncode(comparable) != jsonEncode(old)) {
        setState(() {
          if (viewingDashboard) {
            dashboard = data;
          } else {
            result = data;
          }
          error = null;
        });
      }
    } catch (e) {
      if (mounted && version == requestVersion) {
        final message =
            quiet && (viewingDashboard ? dashboard != null : result != null)
            ? 'Refresh failed; showing previously fetched data. $e'
            : e.toString();
        if (error != message) setState(() => error = message);
      }
    } finally {
      if (quiet) backgroundFetching = false;
      if (!quiet && mounted && version == requestVersion) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> openUser(dynamic row) async {
    if (viewingUser) return;
    viewingUser = true;
    try {
      var id = int.tryParse('${row['id']}');
      if (id == null || id < 1) {
        final username = row['username']?.toString() ?? '';
        final resolved = await widget.api.request(
          '/integrations/sas4/resolve-user?username=${Uri.encodeQueryComponent(username)}',
        );
        id = int.tryParse('${resolved['id']}');
        if (id == null || id < 1) {
          throw const FormatException('User information is unavailable.');
        }
      }
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => Sas4Theme(
            child: Sas4UserDetails(api: widget.api, userId: id!),
          ),
        ),
      );
      if (mounted && saved == true) {
        fetch(page: result?['page'] as int? ?? 1, quiet: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      viewingUser = false;
    }
  }

  Future<void> openRecharge(dynamic row) async {
    final id = int.tryParse('${row['id']}');
    if (id == null ||
        id < 1 ||
        viewingUser ||
        !canEditSection(widget.api.user ?? {}, 'isp_card')) {
      return;
    }
    viewingUser = true;
    try {
      final recharged = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Sas4Recharge(api: widget.api, userId: id),
      );
      if (mounted && recharged == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: AppText('Card recharged successfully.')),
        );
        await fetch(page: result?['page'] as int? ?? 1, quiet: true);
      }
    } finally {
      viewingUser = false;
    }
  }

  Widget dashboardCards() {
    const cards = [
      ('Total users', 'total_users', Icons.people_outline, Color(0xff168ac0)),
      (
        'Active users',
        'active_users',
        Icons.verified_user_outlined,
        Color(0xff27934a),
      ),
      ('Online users', 'online_users', Icons.wifi, Color(0xff0085a3)),
      (
        'Expired users',
        'expired_users',
        Icons.event_busy_outlined,
        Color(0xffd33d43),
      ),
      ('About to expire', 'about_to_expire', Icons.schedule, Color(0xffbb7100)),
      (
        'Balance',
        'balance',
        Icons.account_balance_wallet_outlined,
        Color(0xff7053a0),
      ),
      (
        'Reward points',
        'reward_points',
        Icons.stars_outlined,
        Color(0xff526c78),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 230).floor().clamp(1, 4);
        final width = (constraints.maxWidth - (columns - 1) * 16) / columns;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final card in cards)
              SizedBox(
                width: width,
                child: Sas4Metric(
                  label: card.$1,
                  value: dashboard?[card.$2] == null
                      ? '—'
                      : '${dashboard![card.$2]}',
                  icon: card.$3,
                  color: card.$4,
                  note: dashboard?[card.$2] == null
                      ? (busy ? 'Loading…' : 'Unavailable')
                      : card.$2 == 'about_to_expire'
                      ? 'AirLink expiry window'
                      : ['balance', 'reward_points'].contains(card.$2)
                      ? 'Your AirLink account'
                      : 'From AirLink',
                ),
              ),
          ],
        );
      },
    );
  }

  Widget pageSummary(List<dynamic> rows) {
    final online = rows
        .where(
          (r) => r['online'] == true || '${r['status']}'.contains('online'),
        )
        .length;
    final expired = rows
        .where((r) => '${r['status']}'.contains('expired'))
        .length;
    final active = rows
        .where((r) => '${r['status']}'.startsWith('active'))
        .length;
    final readings = rows.where((r) => r['signal_dbm'] != null).length;
    return Sas4SummaryGrid(
      children: [
        Sas4Metric(
          label: onlineOnly ? 'Online sessions' : 'Matching users',
          value: '${result!['total']}',
          note: 'Current search',
          icon: Icons.people_outline,
          color: Sas4Style.accent,
        ),
        if (!onlineOnly)
          Sas4Metric(
            label: 'Active',
            value: '$active',
            note: 'On this page',
            icon: Icons.verified_user_outlined,
            color: const Color(0xff16834a),
          ),
        Sas4Metric(
          label: onlineOnly ? 'Signal readings' : 'Online',
          value: '${onlineOnly ? readings : online}',
          note: 'On this page',
          icon: Icons.wifi,
          color: const Color(0xff16834a),
        ),
        Sas4Metric(
          label: onlineOnly ? 'Displayed sessions' : 'Expired',
          value: '${onlineOnly ? rows.length : expired}',
          note: 'On this page',
          icon: Icons.schedule,
          color: const Color(0xffb36a05),
        ),
      ],
    );
  }

  String text(dynamic value) =>
      value == null || value.toString().isEmpty ? '—' : value.toString();

  Widget telemetryCell(
    Map<String, dynamic> row, {
    required bool ethernet,
    bool ssid = false,
  }) {
    final vendor = row['detected_vendor'] ?? row['vendor'];
    final port = switch (vendor) {
      'mikrotik' || 'mikrotik_switch' || 'mikrotik_ccr' => 'ether1',
      'ubiquiti' ||
      'ubiquiti_m5' ||
      'ubiquiti_ac' ||
      'ubiquiti_airfiber' => 'eth0',
      _ => null,
    };
    final links = ((row['ethernet_links'] as List?) ?? [])
        .where(
          (link) =>
              port == null || link['name']?.toString().toLowerCase() == port,
        )
        .toList();
    String speed(num mbps) {
      final amount = mbps >= 1000 ? mbps / 1000 : mbps;
      return '${amount.toString().replaceFirst(RegExp(r'\.0$'), '')} ${mbps >= 1000 ? 'Gbps' : 'Mbps'}';
    }

    final String? reading = ssid
        ? row['ssid'] as String?
        : ethernet
        ? (links.isEmpty
              ? null
              : links
                    .map(
                      (link) =>
                          '${link['name']}: ${speed(link['speed_mbps'] as num)}',
                    )
                    .join(' · '))
        : (row['signal_dbm'] == null ? null : '${row['signal_dbm']} dBm');
    final retained =
        row['telemetry_refreshing'] == true ||
        ((row['telemetry_stale_fields'] as List?) ?? []).contains(
          ssid
              ? 'ssid'
              : ethernet
              ? 'ethernet_links'
              : 'signal_dbm',
        );
    final hint = reading != null && retained
        ? 'Last reported reading. It will update when a new device reading is received.'
        : reading != null
        ? (ssid
              ? 'Reported SSID from the authenticated customer device.'
              : ethernet
              ? 'Reported Ethernet link speed from the customer device.'
              : 'Reported signal from the customer device.')
        : switch (row['telemetry_status']) {
            'connecting' =>
              'Checking device identity and available monitoring readings.',
            'identity_only' =>
              'Device brand detected from its public page. Live readings require supported SNMP access; device login is not supported for every brand.',
            'credentials_required' =>
              'Save a device username and password in Device login in the sidebar.',
            'authentication_failed' =>
              'The device rejected the login. Check Device login in the sidebar.',
            'api_unavailable' =>
              'Device login service is unavailable. Check API/web access and connection settings.',
            'snmp_unavailable' =>
              'SNMP v2c/v1 did not respond. Check the community and UDP 161 access.',
            'disabled' => 'Automatic device readings are disabled.',
            'invalid_address' =>
              'This session does not have a usable customer device IP address.',
            'pending' => 'Waiting for the background device check.',
            'stale' => 'The device readings are out of date.',
            'failed' => 'The device login failed.',
            'available' =>
              'The device did not report an unambiguous reading for this link.',
            _ =>
              'Save a device username and password in Device login in the sidebar.',
          };
    return Tooltip(
      message: tr(hint),
      child: reading == null
          ? AppText(
              (row['telemetry_status'] == 'connecting' ||
                      row['telemetry_status'] == 'pending')
                  ? '—'
                  : 'Unavailable',
            )
          : Text(reading),
    );
  }

  String statusLabel(dynamic row) {
    final status = text(row['status']);
    if (row['online'] == false && (status == 'active' || status == 'expired')) {
      return '$status • offline';
    }
    return status;
  }

  Color statusColor(dynamic status) => switch (status) {
    'online' || 'active • online' => const Color(0xff168ac0),
    'active' || 'active • offline' => const Color(0xff27934a),
    'expired' ||
    'expired • offline' ||
    'expired • online' => const Color(0xffbb7100),
    'limited' ||
    'limited • online' ||
    'expired / limited • online' => const Color(0xff8256a2),
    'disabled' || 'disabled • online' => const Color(0xffd33d43),
    'zombie' => const Color(0xff263238),
    _ => Sas4Style.muted,
  };

  @override
  Widget build(BuildContext context) {
    if (!canConnect) {
      return const AppText(
        'Manager access is required to connect and view AirLink clients.',
      );
    }
    final rows = (result?['clients'] as List?) ?? [];
    final page = result?['page'] as int? ?? 1;
    final lastPage = result?['last_page'] as int? ?? 1;
    final collectionStatus = result?['collection_status'];
    final waitingForSnapshot =
        onlineOnly &&
        (collectionStatus == 'warming' || collectionStatus == 'unavailable');
    return Sas4Page(
      subtitle: viewingDashboard
          ? 'Your subscribers and service access at a glance.'
          : onlineOnly
          ? 'Monitor active sessions and customer connections.'
          : 'Manage subscribers and service access.',
      panelTitle: viewingDashboard
          ? 'Account overview'
          : onlineOnly
          ? 'Live sessions'
          : 'Users overview',
      overview: !viewingDashboard && result != null && !waitingForSnapshot
          ? pageSummary(rows)
          : null,
      title: viewingDashboard
          ? 'Dashboard'
          : onlineOnly
          ? 'Online users'
          : 'Users list',
      icon: viewingDashboard
          ? Icons.dashboard_outlined
          : onlineOnly
          ? Icons.wifi
          : Icons.people_outline,
      summary: !viewingDashboard && result != null
          ? '${result!['total']} ${tr('records')}'
          : null,
      actions: [
        IconButton(
          tooltip: tr(viewingDashboard ? 'Refresh' : 'Refresh users'),
          onPressed: busy || !configured ? null : () => fetch(page: page),
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppText(
            'Your AirLink account • Automatic background updates',
            style: TextStyle(fontSize: 12, color: Sas4Style.muted),
          ),
          const SizedBox(height: 12),
          if (!busy && !configured)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: AppText(
                'Open AirLink connection below Settings in the sidebar to set up your connection.',
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: LinearProgressIndicator(),
            ),
          if (viewingDashboard) ...[
            const SizedBox(height: 20),
            if (dashboard?['collection_status'] == 'warming')
              const Text('Waiting for the first background dashboard reading…'),
            if (dashboard?['collection_status'] == 'unavailable')
              const Text(
                'AirLink dashboard is temporarily unavailable. Automatic retry is active.',
              ),
            if (dashboard?['collection_status'] == 'stale')
              const Text(
                'AirLink is temporarily unavailable. Showing the last collected dashboard.',
              ),
            dashboardCards(),
            for (final warning in (dashboard?['warnings'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '$warning',
                  style: TextStyle(color: const Color(0xff995000)),
                ),
              ),
            if (dashboard?['fetched_at'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Fetched ${DateTime.tryParse(dashboard!['fetched_at'])?.toLocal().toString().split('.').first ?? 'now'}',
                  style: TextStyle(fontSize: 12, color: Sas4Style.muted),
                ),
              ),
          ],
          if (configured && !viewingDashboard) ...[
            const SizedBox(height: 12),
            Sas4Toolbar(
              actions: [
                if (!onlineOnly)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            viewingUser = true;
                            try {
                              await showDialog<void>(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) =>
                                    Sas4ExportDialog(api: widget.api),
                              );
                            } finally {
                              viewingUser = false;
                            }
                          },
                    icon: const Icon(Icons.download, size: 16),
                    label: const AppText('Export all users to Excel'),
                  ),
              ],
              filters: [
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: search,
                    style: const TextStyle(fontSize: 14),
                    enabled: !busy,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      prefixIconConstraints: BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      prefixIcon: Icon(Icons.search, size: 18),
                      hintText: tr('Search users'),
                    ),
                    onSubmitted: (_) => fetch(newSearch: true),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    textStyle: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 14,
                    ),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: busy ? null : () => fetch(newSearch: true),
                  child: const AppText('Search'),
                ),
                if (onlineOnly)
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<int>(
                      key: const ValueKey('online-users-page-size'),
                      initialValue: usersPerPage,
                      decoration: const InputDecoration(
                        labelText: 'Users per page',
                        isDense: true,
                      ),
                      items: [
                        for (final count in [10, 25, 50, 100])
                          DropdownMenuItem(value: count, child: Text('$count')),
                      ],
                      onChanged: busy
                          ? null
                          : (count) {
                              if (count == null || count == usersPerPage) {
                                return;
                              }
                              setState(() => usersPerPage = count);
                              fetch();
                            },
                    ),
                  ),
              ],
            ),
          ],
          if (result != null && !viewingDashboard) ...[
            const SizedBox(height: 12),
            const Sas4StatusLegend(),
            const SizedBox(height: 12),
            if (onlineOnly && collectionStatus == 'stale')
              const AppText(
                'Background refresh is delayed. Showing the last collected sessions.',
              ),
            if (waitingForSnapshot)
              AppText(
                collectionStatus == 'warming'
                    ? 'Collecting online sessions in the background. This page will update automatically.'
                    : 'Online sessions are temporarily unavailable. Background collection will retry automatically.',
              ),
            if (!waitingForSnapshot)
              Text(
                '${result!['total']} ${onlineOnly ? 'online users' : 'users'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            if (waitingForSnapshot)
              const SizedBox.shrink()
            else if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: AppText('No users match this search.'),
              )
            else
              Sas4Table(
                child: DataTable(
                  showCheckboxColumn: false,
                  headingRowHeight: 42,
                  dataRowMinHeight: 64,
                  dataRowMaxHeight: 64,
                  horizontalMargin: 10,
                  columnSpacing: 24,
                  headingTextStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  dataTextStyle: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  columns: [
                    for (final label in [
                      'Subscriber',
                      if (!onlineOnly) 'Profile',
                      if (onlineOnly) ...[
                        'IP address',
                        'Device type',
                        'Ethernet speed',
                        'Signal',
                        'SSID',
                      ],
                      'Expiration',
                      'AirLink manager',
                      'Status',
                      if (!onlineOnly) 'Recharge card',
                    ])
                      DataColumn(label: AppText(label)),
                  ],
                  rows: rows
                      .map(
                        (row) => DataRow(
                          cells: [
                            DataCell(
                              SizedBox(
                                width: 190,
                                child: Sas4Identity(
                                  username: text(row['username']),
                                  name: row['name']?.toString(),
                                ),
                              ),
                              onTap:
                                  (int.tryParse('${row['id']}') ?? 0) > 0 ||
                                      (row['username']?.toString().isNotEmpty ??
                                          false)
                                  ? () => openUser(row)
                                  : null,
                            ),
                            if (!onlineOnly)
                              DataCell(Text(text(row['profile']))),
                            if (onlineOnly) ...[
                              DataCell(SelectableText(text(row['ip_address']))),
                              DataCell(
                                Text(
                                  row['vendor_label']?.toString() ??
                                      tr('Unknown / Generic'),
                                ),
                              ),
                              DataCell(telemetryCell(row, ethernet: true)),
                              DataCell(telemetryCell(row, ethernet: false)),
                              DataCell(
                                telemetryCell(row, ethernet: false, ssid: true),
                              ),
                            ],
                            DataCell(Text(text(row['expiration']))),
                            DataCell(Text(text(row['manager']))),
                            DataCell(
                              Sas4StatusBadge(
                                label: statusLabel(
                                  row,
                                ).split(' • ').map(tr).join(' • '),
                                color: statusColor(statusLabel(row)),
                              ),
                            ),
                            if (!onlineOnly)
                              DataCell(
                                OutlinedButton.icon(
                                  onPressed:
                                      (int.tryParse('${row['id']}') ?? 0) > 0 &&
                                          canEditSection(
                                            widget.api.user ?? {},
                                            'isp_card',
                                          )
                                      ? () => openRecharge(row)
                                      : null,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 36),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  icon: const Icon(Icons.credit_card, size: 16),
                                  label: const AppText('Recharge'),
                                ),
                              ),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
            if (onlineOnly) ...[
              const SizedBox(height: 16),
              const Sas4InfoStrip(
                text:
                    'Missing device readings are marked unavailable. Last reported values remain visible while refreshing.',
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    textStyle: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 14,
                    ),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: busy || page <= 1
                      ? null
                      : () => fetch(page: page - 1),
                  icon: const Icon(Icons.chevron_left, size: 16),
                  label: const AppText('Previous'),
                ),
                Text(
                  'Page $page of $lastPage',
                  style: const TextStyle(fontSize: 14),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    textStyle: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 14,
                    ),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: busy || page >= lastPage
                      ? null
                      : () => fetch(page: page + 1),
                  icon: const Icon(Icons.chevron_right, size: 16),
                  label: const AppText('Next'),
                ),
                Text(
                  result!['fetched_at'] == null
                      ? (onlineOnly
                            ? 'Waiting for the first background collection'
                            : 'Collection time unavailable')
                      : 'Fetched ${DateTime.tryParse(result!['fetched_at'])?.toLocal().toString().split('.').first ?? result!['fetched_at']}',
                  style: TextStyle(fontSize: 12, color: Sas4Style.muted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
