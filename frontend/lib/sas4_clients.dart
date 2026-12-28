import 'sas4_design.dart';
import 'app_language.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'sas4_user_actions.dart';

import 'api.dart';
import 'device_ip_link.dart';
import 'online_device_dialog.dart';
import 'section_access.dart';
import 'sas4_dashboard_tiles.dart';
import 'sas4_user_details.dart';
import 'sas4_recharge.dart';
import 'sas4_export.dart';

/// User lists that can be opened from a dashboard tile.
enum IspUserFilter {
  active('Active users'),
  expired('Expired users'),
  expiring('About to expire');

  const IspUserFilter(this.label);
  final String label;
}

class Sas4Clients extends StatefulWidget {
  final Api api;
  final bool showDashboard;
  final bool showOnline;
  final IspUserFilter? userFilter;
  final void Function(int section, {IspUserFilter? filter})? onNavigate;
  const Sas4Clients({
    super.key,
    required this.api,
    this.showDashboard = true,
    this.showOnline = false,
    this.userFilter,
    this.onNavigate,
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
  Map<String, dynamic> actions = {};
  List<String> bulkActions = [];
  final selectedUsers = <int>{};
  String? actionsError;
  bool actionsLoading = false;
  bool get canSelect => !onlineOnly && bulkActions.isNotEmpty;

  String? error;
  Map<String, dynamic>? result;
  Map<String, dynamic>? dashboard;
  bool viewingDashboard = true;
  bool onlineOnly = false;
  int usersPerPage = 10;
  String currentSearch = '';
  IspUserFilter? get userFilter => onlineOnly ? null : widget.userFilter;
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
      if (configured) {
        if (!viewingDashboard && !onlineOnly) unawaited(loadActions());
        await fetch();
      }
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
    if (!quiet) selectedUsers.clear();
    if (newSearch) currentSearch = search.text.trim();
    try {
      final path = viewingDashboard
          ? '/integrations/sas4/dashboard'
          : '/integrations/sas4/${onlineOnly ? 'online' : 'clients'}?page=$page&search=${Uri.encodeQueryComponent(currentSearch)}${onlineOnly ? '&count=$usersPerPage' : ''}${userFilter == null ? '' : '&status=${userFilter!.name}'}';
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

  Future<void> loadActions() async {
    if (actionsLoading) return;
    setState(() => actionsLoading = true);
    try {
      final data = await widget.api.request('/integrations/sas4/user-actions');
      if (!mounted) return;
      setState(() {
        actions = Map<String, dynamic>.from(data['actions'] as Map);
        bulkActions = List<String>.from(data['bulk_actions'] as List);
        actionsError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          actions = {};
          bulkActions = [];
          actionsError = 'User actions could not be loaded.';
        });
      }
    } finally {
      if (mounted) setState(() => actionsLoading = false);
    }
  }

  void selectUser(int id, bool selected) {
    setState(() {
      if (selected && selectedUsers.length < 50) {
        selectedUsers.add(id);
      } else {
        selectedUsers.remove(id);
      }
    });
  }

  Future<void> performAction(
    String action, {
    Map<String, dynamic>? row,
    List<int>? ids,
  }) async {
    if (viewingUser) return;
    if (action == 'view' ||
        action == 'edit' ||
        action == 'recharge' ||
        action == 'activate' && ids == null ||
        action == 'extend') {
      await openUser(
        row!,
        recharge: ['recharge', 'activate', 'extend'].contains(action),
        edit: action == 'edit',
        initialMethod: action == 'extend'
            ? 'extend'
            : action == 'activate'
            ? 'credit'
            : null,
      );
      return;
    }
    final id = int.tryParse('${row?['id']}');
    if (action == 'edit_new_tab') {
      if (id == null) return;
      if (kIsWeb) {
        final opened = await launchUrl(
          Uri.base.replace(
            path: '/airlink',
            queryParameters: {'isp_user': '$id'},
            fragment: '',
          ),
          webOnlyWindowName: '_blank',
        );
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: AppText('Allow pop-ups to open the user in a new tab.'),
            ),
          );
        }
      } else {
        await openUser(row!, edit: true);
      }
      return;
    }
    if (action != 'create' && ids == null && (id == null || id < 1)) return;
    viewingUser = true;
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Sas4UserActionDialog(
          api: widget.api,
          action: action,
          userIds: ids ?? (id == null ? [] : [id]),
        ),
      );
      if (!mounted) return;
      if (saved == true) {
        setState(selectedUsers.clear);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: AppText('User action completed.')),
        );
      }
      unawaited(fetch(page: result?['page'] as int? ?? 1, quiet: true));
      unawaited(loadActions());
    } finally {
      viewingUser = false;
    }
  }

  Future<void> openDevice(dynamic row) async {
    if (viewingUser || !canLoginOnlineDevice(widget.api.user ?? {})) return;
    viewingUser = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OnlineDeviceDialog(
          api: widget.api,
          row: Map<String, dynamic>.from(row),
        ),
      );
    } finally {
      viewingUser = false;
    }
  }

  Future<void> openUser(
    dynamic row, {
    bool recharge = false,
    bool edit = false,
    String? initialMethod,
  }) async {
    if (viewingUser ||
        (recharge && !canEditSection(widget.api.user ?? {}, 'isp_card'))) {
      return;
    }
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
      final saved = recharge
          ? await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => Sas4Recharge(
                api: widget.api,
                userId: id!,
                initialMethod: initialMethod,
              ),
            )
          : await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => Sas4Theme(
                  child: Sas4UserDetails(
                    api: widget.api,
                    userId: id!,
                    startEditing: edit,
                  ),
                ),
              ),
            );
      if (mounted) {
        if (recharge && saved == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: AppText('Subscription updated successfully.'),
            ),
          );
        }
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

  void openTile(String field) => switch (field) {
    'online_users' => widget.onNavigate!(2),
    'active_users' => widget.onNavigate!(1, filter: IspUserFilter.active),
    'expired_users' => widget.onNavigate!(1, filter: IspUserFilter.expired),
    'about_to_expire' => widget.onNavigate!(1, filter: IspUserFilter.expiring),
    _ => widget.onNavigate!(1),
  };

  Widget pageSummary(List<dynamic> rows) => Sas4SummaryLine(
    items: [
      (
        label: onlineOnly ? 'Online sessions' : 'Matching users',
        value: '${result!['total']}',
      ),
      (label: 'On this page', value: '${rows.length}'),
    ],
  );

  Future<void> exportUsers() async {
    if (!canExportIspUsers(widget.api.user ?? {})) return;
    viewingUser = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Sas4ExportDialog(api: widget.api),
      );
    } finally {
      viewingUser = false;
    }
  }

  Widget searchTools() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: search,
              enabled: !busy,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: tr('Search users'),
                suffixIcon: currentSearch.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tr('Clear search'),
                        onPressed: busy
                            ? null
                            : () {
                                search.clear();
                                fetch(newSearch: true);
                              },
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
              onSubmitted: (_) => fetch(newSearch: true),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: busy ? null : () => fetch(newSearch: true),
            child: const AppText('Search'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (!onlineOnly && actions['create'] == true)
            FilledButton.icon(
              onPressed: busy || viewingUser
                  ? null
                  : () => performAction('create'),
              icon: const Icon(Icons.person_add_outlined, size: 18),
              label: const AppText('Add user'),
            ),
          if (canSelect && selectedUsers.isNotEmpty) ...[
            Text('${selectedUsers.length} selected'),
            PopupMenuButton<String>(
              tooltip: tr('Actions for selected users'),
              onSelected: (action) =>
                  performAction(action, ids: selectedUsers.toList()..sort()),
              itemBuilder: (_) => [
                for (final action in bulkActions)
                  PopupMenuItem(
                    value: action,
                    child: AppText(userActionLabels[action]!),
                  ),
              ],
              icon: const Icon(Icons.more_horiz),
            ),
            TextButton(
              onPressed: () => setState(selectedUsers.clear),
              child: const AppText('Clear selection'),
            ),
          ],
          if (!onlineOnly && actionsLoading)
            const Text('Loading user actions…'),
          if (!onlineOnly && actionsError != null)
            TextButton.icon(
              onPressed: loadActions,
              icon: const Icon(Icons.refresh),
              label: AppText('$actionsError Retry'),
            ),
          if (userFilter != null && widget.onNavigate != null)
            OutlinedButton.icon(
              key: const ValueKey('show-all-isp-users'),
              onPressed: () => widget.onNavigate!(1),
              icon: const Icon(Icons.close, size: 18),
              label: const AppText('Show all users'),
            ),
          if (!onlineOnly && canExportIspUsers(widget.api.user ?? {}))
            TextButton.icon(
              onPressed: busy ? null : exportUsers,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const AppText('Export all users to Excel'),
            ),
          if (onlineOnly)
            SizedBox(
              width: 160,
              child: DropdownButtonFormField<int>(
                key: const ValueKey('online-users-page-size'),
                initialValue: usersPerPage,
                decoration: InputDecoration(
                  labelText: tr('Users per page'),
                  isDense: true,
                ),
                items: [
                  for (final count in [10, 25, 50, 100])
                    DropdownMenuItem(value: count, child: Text('$count')),
                ],
                onChanged: busy
                    ? null
                    : (count) {
                        if (count == null || count == usersPerPage) return;
                        setState(() => usersPerPage = count);
                        fetch();
                      },
              ),
            ),
          const AppText(
            'Updates automatically',
            style: TextStyle(fontSize: 12, color: Sas4Style.muted),
          ),
        ],
      ),
    ],
  );

  Widget subscriberMenu(Map<String, dynamic> row) => PopupMenuButton<String>(
    tooltip: tr('Subscriber actions'),
    enabled:
        (int.tryParse('${row['id']}') ?? 0) > 0 ||
        (row['username']?.toString().isNotEmpty ?? false),
    onSelected: (action) => performAction(action, row: row),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'recharge',
        enabled: canEditSection(widget.api.user ?? {}, 'isp_card'),
        child: const Row(
          children: [
            Icon(Icons.add_card, size: 18),
            SizedBox(width: 10),
            AppText('Recharge card'),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'view',
        child: Row(
          children: [
            Icon(Icons.person_outline, size: 18),
            SizedBox(width: 10),
            AppText('View profile'),
          ],
        ),
      ),
      if (!onlineOnly)
        for (final entry in userActionLabels.entries)
          if (entry.key != 'create' && actions[entry.key] == true)
            PopupMenuItem(value: entry.key, child: AppText(entry.value)),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Sas4Identity(
        showInitials: false,
        username: text(row['username']),
        name: row['name']?.toString(),
        statusColor: statusColor(statusLabel(row)),
        statusLabel: statusLabel(row).split(' • ').map(tr).join(' • '),
      ),
    ),
  );

  Widget customerCard(Map<String, dynamic> row) {
    final canOpen =
        (int.tryParse('${row['id']}') ?? 0) > 0 ||
        (row['username']?.toString().isNotEmpty ?? false);
    Widget detail(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(
            label,
            style: const TextStyle(color: Sas4Style.muted, fontSize: 12),
          ),
          const SizedBox(height: 3),
          value,
        ],
      ),
    );
    return Padding(
      key: ValueKey('subscriber-card-${row['id'] ?? row['username']}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Sas4Style.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (canSelect && int.tryParse('${row['id']}') != null)
                    Checkbox(
                      value: selectedUsers.contains(int.parse('${row['id']}')),
                      semanticLabel: 'Select ${row['username']}',
                      onChanged: (value) =>
                          selectUser(int.parse('${row['id']}'), value == true),
                    ),
                  Expanded(child: subscriberMenu(row)),
                ],
              ),
              const SizedBox(height: 12),
              if (!onlineOnly) ...[
                detail(
                  'Profile',
                  Text(
                    text(row['profile']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                detail('Expiration', Text(text(row['expiration']))),
                detail('AirLink manager', Text(text(row['manager']))),
              ] else ...[
                detail(
                  'IP address',
                  DeviceIpLink(
                    row['ip_address'],
                    onLogin: canLoginOnlineDevice(widget.api.user ?? {})
                        ? () => openDevice(row)
                        : null,
                  ),
                ),
                detail(
                  'Device type',
                  Text(
                    row['vendor_label']?.toString() ?? tr('Unknown / Generic'),
                  ),
                ),
                detail('Signal', telemetryCell(row, ethernet: false)),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title: const AppText('Connection details'),
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          detail(
                            'Ethernet speed',
                            telemetryCell(row, ethernet: true),
                          ),
                          detail(
                            'SSID',
                            telemetryCell(row, ethernet: false, ssid: true),
                          ),
                          detail('Expiration', Text(text(row['expiration']))),
                          detail('AirLink manager', Text(text(row['manager']))),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: canOpen ? () => openUser(row) : null,
                    icon: const Icon(Icons.person_outline, size: 18),
                    label: const AppText('View details'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
              'Device brand detected. Live readings require supported SNMP access; device login is not supported for every brand.',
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
    if (row['online'] is bool && (status == 'active' || status == 'expired')) {
      return '$status • ${row['online'] == true ? 'online' : 'offline'}';
    }
    return status;
  }

  Color statusColor(dynamic status) => switch (status) {
    'online' || 'active • online' => const Color(0xff168ac0),
    'active' || 'active • offline' => const Color(0xff27934a),
    'expired • online' => const Color(0xffd97706),
    'expired' || 'expired • offline' => const Color(0xffd33d43),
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
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          Sas4DashboardTiles(
            data: dashboard,
            busy: busy,
            onOpen: widget.onNavigate == null ? null : openTile,
          ),
          for (final warning in (dashboard?['warnings'] as List? ?? []))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '$warning',
                style: TextStyle(color: const Color(0xff995000)),
              ),
            ),
        ],
        if (configured && !viewingDashboard) ...[searchTools()],
        if (result != null && !viewingDashboard) ...[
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
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
          if (waitingForSnapshot)
            const SizedBox.shrink()
          else if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: AppText('No users match this search.'),
            )
          else
            LayoutBuilder(
              builder: (context, box) => box.maxWidth < 900
                  ? Column(
                      key: const ValueKey('subscriber-list'),
                      children: [
                        for (final row in rows)
                          customerCard(Map<String, dynamic>.from(row)),
                      ],
                    )
                  : Sas4Table(
                      child: DataTable(
                        showCheckboxColumn: canSelect,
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
                          ])
                            DataColumn(label: AppText(label)),
                        ],
                        rows: rows
                            .map(
                              (row) => DataRow(
                                selected: selectedUsers.contains(
                                  int.tryParse('${row['id']}'),
                                ),
                                onSelectChanged:
                                    canSelect &&
                                        int.tryParse('${row['id']}') != null
                                    ? (value) => selectUser(
                                        int.parse('${row['id']}'),
                                        value == true,
                                      )
                                    : null,
                                cells: [
                                  DataCell(
                                    SizedBox(
                                      width: 190,
                                      child: subscriberMenu(
                                        Map<String, dynamic>.from(row),
                                      ),
                                    ),
                                  ),
                                  if (!onlineOnly)
                                    DataCell(Text(text(row['profile']))),
                                  if (onlineOnly) ...[
                                    DataCell(
                                      DeviceIpLink(
                                        row['ip_address'],
                                        onLogin:
                                            canLoginOnlineDevice(
                                              widget.api.user ?? {},
                                            )
                                            ? () => openDevice(row)
                                            : null,
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        row['vendor_label']?.toString() ??
                                            tr('Unknown / Generic'),
                                      ),
                                    ),
                                    DataCell(
                                      telemetryCell(row, ethernet: true),
                                    ),
                                    DataCell(
                                      telemetryCell(row, ethernet: false),
                                    ),
                                    DataCell(
                                      telemetryCell(
                                        row,
                                        ethernet: false,
                                        ssid: true,
                                      ),
                                    ),
                                  ],
                                  DataCell(Text(text(row['expiration']))),
                                  DataCell(Text(text(row['manager']))),
                                ],
                              ),
                            )
                            .toList(),
                      ),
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
    );
    if (viewingDashboard) return content;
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
          : userFilter?.label ?? 'Users list',
      icon: viewingDashboard
          ? Icons.dashboard_outlined
          : onlineOnly
          ? Icons.wifi
          : Icons.people_outline,
      actions: [
        IconButton(
          tooltip: tr(viewingDashboard ? 'Refresh' : 'Refresh users'),
          onPressed: busy || !configured
              ? null
              : () {
                  if (!onlineOnly && !viewingDashboard) {
                    unawaited(loadActions());
                  }
                  fetch(page: page);
                },
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: content,
    );
  }
}
