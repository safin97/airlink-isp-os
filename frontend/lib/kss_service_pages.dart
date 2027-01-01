import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_qr_view.dart';
import 'kss_flights.dart' show iqd;

String miniRequestKey() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';
String miniTime(Object? value) =>
    DateTime.tryParse('$value')?.toLocal().toString().substring(0, 16) ??
    '$value';
String miniError(Object e) =>
    e is ZosError ? tr(e.message) : tr('Something went wrong. Try again.');
Future<void> miniPush(BuildContext context, String title, Widget child) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(tr(title))),
          body: child,
        ),
      ),
    );

class MiniHero extends StatelessWidget {
  const MiniHero({
    super.key,
    required this.title,
    required this.subtitle,
    required this.illustration,
  });
  final String title, subtitle;
  final int illustration;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      gradient: LinearGradient(
        colors: [
          Theme.of(context).colorScheme.primaryContainer,
          Theme.of(context).colorScheme.surfaceContainer,
        ],
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(title),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(tr(subtitle), style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
        const SizedBox(width: 12),
        KssIllustration(illustration, size: 88),
      ],
    ),
  );
}

class KssServiceInventory extends StatefulWidget {
  const KssServiceInventory({
    super.key,
    required this.appId,
    required this.kind,
    required this.session,
  });
  final String appId, kind;
  final KssSession session;
  @override
  State<KssServiceInventory> createState() => _KssServiceInventoryState();
}

class _KssServiceInventoryState extends State<KssServiceInventory> {
  List<Map<String, dynamic>>? rows;
  String search = '', category = '', error = '';
  Timer? refreshTimer, searchTimer;
  int? nextOffset;
  LatLng? nearby;
  bool savedOnly = false;
  Set<String> saved = {};
  Map<String, dynamic> profile = {};
  String get resourceKind => switch (widget.kind) {
    'bus' => 'departure',
    'hotels' => 'room',
    'jobs' => 'job',
    'airport' => 'flight',
    _ => 'provider',
  };
  @override
  void initState() {
    super.initState();
    load();
    refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => load());
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    searchTimer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/resources?kind=$resourceKind&q=${Uri.encodeQueryComponent(search)}',
        ),
      );
      if (widget.session.client.signedIn) {
        profile = kssMap(
          await widget.session.client.call(
            '/zos/kss/services/${widget.appId}/profile',
          ),
        );
      }
      if (mounted) {
        setState(() {
          rows = [for (final x in data['resources'] as List? ?? []) kssMap(x)];
          nextOffset = data['next_offset'] as int?;
          saved = {for (final x in profile['saved'] as List? ?? []) '$x'};
          error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> more() async {
    if (nextOffset == null) return;
    try {
      final data = await widget.session.client.call(
        '/zos/kss/services/${widget.appId}/resources?kind=$resourceKind&offset=$nextOffset&q=${Uri.encodeQueryComponent(search)}',
      );
      if (mounted) {
        setState(() {
          rows?.addAll([
            for (final r in data['resources'] as List? ?? []) kssMap(r),
          ]);
          nextOffset = data['next_offset'] as int?;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> findNearby() async {
    try {
      final position = await watchPosition().first.timeout(
        const Duration(seconds: 20),
      );
      if (mounted) setState(() => nearby = LatLng(position.lat, position.lng));
    } catch (e) {
      if (mounted) {
        setState(
          () => error = tr('Location unavailable. Choose a point on the map.'),
        );
      }
    }
  }

  double distance(Map<String, dynamic> row) =>
      nearby == null || row['lat'] == null || row['lng'] == null
      ? double.infinity
      : const Distance().as(
          LengthUnit.Kilometer,
          nearby!,
          LatLng(
            (row['lat'] as num).toDouble(),
            (row['lng'] as num).toDouble(),
          ),
        );

  Future<void> favorite(Map<String, dynamic> row) async {
    if (!await widget.session.signIn(context)) return;
    final id = '${row['id']}';
    try {
      profile = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/profile',
        ),
      );
      final next = {for (final x in profile['saved'] as List? ?? []) '$x'};
      next.contains(id) ? next.remove(id) : next.add(id);
      await widget.session.client.call(
        '/zos/kss/services/${widget.appId}/profile',
        method: 'PUT',
        body: {...profile, 'saved': next.toList()},
      );
      if (mounted) setState(() => saved = next);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, icon) = switch (widget.kind) {
      'bus' => (
        'Plan your bus journey',
        'Stations, timetables and reserved seats',
        1,
      ),
      'hotels' => (
        'Find your next stay',
        'Rooms, dates and verified inventory',
        4,
      ),
      'jobs' => (
        'Your next opportunity',
        'Explore vacancies and apply with your CV',
        9,
      ),
      'airport' => (
        'Your airport companion',
        'Published schedules and flight requests',
        3,
      ),
      _ => ('Service providers', 'Explore available providers', 11),
    };
    final shown = (rows ?? [])
        .where(
          (r) =>
              (category.isEmpty || r['category'] == category) &&
              (!savedOnly || saved.contains(r['id'])) &&
              '${kssWords(r['title'])} ${r['city']} ${r['origin']} ${r['destination']} ${r['flight_number']} ${r['category']}'
                  .toLowerCase()
                  .contains(search.toLowerCase()),
        )
        .toList();
    if (nearby != null) {
      shown.sort((a, b) => distance(a).compareTo(distance(b)));
    }
    final categories = {
      for (final r in rows ?? <Map<String, dynamic>>[])
        if ('${r['category'] ?? ''}'.isNotEmpty) '${r['category']}',
    };
    return RefreshIndicator(
      onRefresh: load,
      child: KssPageBody(
        children: [
          MiniHero(title: title, subtitle: subtitle, illustration: icon),
          const SizedBox(height: 20),
          TextField(
            onChanged: (v) {
              setState(() => search = v);
              searchTimer?.cancel();
              searchTimer = Timer(const Duration(milliseconds: 400), load);
            },
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr(
                widget.kind == 'airport'
                    ? 'Flight number or destination'
                    : 'Search by name, city or category',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: Text(tr('Saved')),
                selected: savedOnly,
                onSelected: (v) => setState(() => savedOnly = v),
              ),
              if (resourceKind == 'provider')
                ActionChip(
                  label: Text(tr('Nearby')),
                  avatar: const Icon(Icons.my_location, size: 18),
                  onPressed: findNearby,
                ),
              for (final c in categories)
                ChoiceChip(
                  label: Text(c),
                  selected: category == c,
                  onSelected: (v) => setState(() => category = v ? c : ''),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (error.isNotEmpty) KssEmpty(error, retry: load),
          if (rows == null && error.isEmpty)
            const Center(child: CircularProgressIndicator()),
          if (rows != null && shown.isEmpty)
            KssEmpty(
              tr('No published inventory yet. Please check again soon.'),
              icon: Icons.event_available_outlined,
            ),
          if (widget.kind == 'airport')
            Text(tr('Save a flight to receive status updates.')),
          if (widget.kind == 'airport')
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                tr(
                  'Schedules are entered by airport staff. A live flight feed is not connected.',
                ),
              ),
            ),
          for (final row in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ('${row['image'] ?? ''}'.isNotEmpty)
                      KssImage(
                        '${row['image']}',
                        height: 160,
                        width: double.infinity,
                      ),
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  kssWords(row['title']),
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              IconButton(
                                onPressed: () => favorite(row),
                                tooltip: tr('Saved'),
                                icon: Icon(
                                  saved.contains(row['id'])
                                      ? Icons.bookmark
                                      : Icons.bookmark_border,
                                ),
                              ),
                            ],
                          ),
                          if (nearby != null && distance(row).isFinite)
                            Text(
                              '${distance(row).toStringAsFixed(1)} ${tr('km')}',
                            ),
                          if ('${row['city'] ?? ''}'.isNotEmpty)
                            Text('${row['city']}'),
                          if (widget.kind == 'bus')
                            Text(
                              '${row['origin']} → ${row['destination']}\n${miniTime(row['departure_at'])}',
                            ),
                          if (widget.kind == 'airport')
                            Text(
                              '${row['flight_number']} · ${tr('${row['flight_status']}')}\n${row['origin']} → ${row['destination']}\n${miniTime(row['departure_at'])}',
                            ),
                          if (kssWords(row['description']).isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                kssWords(row['description']),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (row['rating'] != null)
                            Text('★ ${row['rating']} (${row['review_count']})'),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final f in row['facilities'] as List? ?? [])
                                Chip(label: Text('$f')),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.kind == 'provider'
                                      ? '${row['address'] ?? ''}'
                                      : widget.kind == 'jobs'
                                      ? tr('${row['employment']}')
                                      : widget.kind == 'airport'
                                      ? '${row['source']}'
                                      : iqd(
                                          (row['price_iqd'] as num? ?? 0)
                                              .toInt(),
                                        ),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              FilledButton(
                                onPressed: () => miniPush(
                                  context,
                                  kssWords(row['title']),
                                  KssResourceDetail(
                                    appId: widget.appId,
                                    kind: widget.kind,
                                    row: row,
                                    session: widget.session,
                                    onChanged: load,
                                  ),
                                ),
                                child: Text(
                                  tr(
                                    widget.kind == 'jobs'
                                        ? 'View job'
                                        : 'View details',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (nextOffset != null)
            TextButton(onPressed: more, child: Text(tr('Load more'))),
        ],
      ),
    );
  }
}

class KssResourceDetail extends StatefulWidget {
  const KssResourceDetail({
    super.key,
    required this.appId,
    required this.kind,
    required this.row,
    required this.session,
    required this.onChanged,
  });
  final String appId, kind;
  final Map<String, dynamic> row;
  final KssSession session;
  final Future<void> Function() onChanged;
  @override
  State<KssResourceDetail> createState() => _KssResourceDetailState();
}

class _KssResourceDetailState extends State<KssResourceDetail> {
  final note = TextEditingController(), names = TextEditingController();
  final requestKey = miniRequestKey();
  final seats = <int>{};
  int units = 1, guests = 1;
  DateTimeRange? dates;
  String? document, error;
  bool busy = false;
  @override
  void dispose() {
    note.dispose();
    names.dispose();
    super.dispose();
  }

  Future<void> book() async {
    if (!await widget.session.signIn(context)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/bookings',
          method: 'POST',
          body: {
            'kind': widget.kind,
            'resource_id': widget.row['id'],
            'idempotency_key': requestKey,
            'units': widget.kind == 'bus' ? seats.length : units,
            'guests': guests,
            'seats': seats.toList(),
            'passengers': names.text
                .split('\n')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList(),
            if (dates != null)
              'start_date': dates!.start.toIso8601String().substring(0, 10),
            if (dates != null)
              'end_date': dates!.end.toIso8601String().substring(0, 10),
            'note': note.text,
            'document_id': document,
          },
        ),
      );
      await widget.onChanged();
      if (mounted) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(tr('Confirmation'))),
              body: KssBookingDetail(initial: result, session: widget.session),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final taken = {for (final s in r['reserved_seats'] as List? ?? []) s};
    return KssPageBody(
      children: [
        if ('${r['image'] ?? ''}'.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: KssImage(
              '${r['image']}',
              height: 230,
              width: double.infinity,
            ),
          ),
        const SizedBox(height: 16),
        Text(
          kssWords(r['title']),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        Text(kssWords(r['description'])),
        if ('${r['address'] ?? ''}'.isNotEmpty) Text('${r['address']}'),
        if ('${r['phone'] ?? ''}'.isNotEmpty)
          TextButton.icon(
            onPressed: () =>
                launchUrl(Uri(scheme: 'tel', path: '${r['phone']}')),
            icon: const Icon(Icons.call),
            label: Text('${r['phone']}'),
          ),
        if (kssMap(r['provider']).isNotEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.business_outlined),
              title: Text(kssWords(kssMap(r['provider'])['title'])),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => miniPush(
                context,
                'Provider',
                KssResourceDetail(
                  appId: widget.appId,
                  kind: 'provider',
                  row: kssMap(r['provider']),
                  session: widget.session,
                  onChanged: widget.onChanged,
                ),
              ),
            ),
          ),

        if (r['lat'] != null && r['lng'] != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: MiniMap(
              lat: (r['lat'] as num).toDouble(),
              lng: (r['lng'] as num).toDouble(),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final f in r['facilities'] as List? ?? [])
              Chip(label: Text('$f')),
          ],
        ),
        const SizedBox(height: 16),
        if (widget.kind == 'bus') ...[
          Text(
            '${r['origin']} → ${r['destination']}\n${miniTime(r['departure_at'])}',
          ),
          const SizedBox(height: 16),
          Text(tr('Choose seats')),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 1; i <= (r['capacity'] as num? ?? 1).toInt(); i++)
                FilterChip(
                  label: Text('$i'),
                  selected: seats.contains(i),
                  onSelected: taken.contains(i)
                      ? null
                      : (v) => setState(() {
                          v ? seats.add(i) : seats.remove(i);
                        }),
                ),
            ],
          ),
          TextField(
            controller: names,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: tr('Passenger names, one per line'),
            ),
          ),
          Text(
            '${tr('Seats')}: ${seats.length} · ${iqd((r['price_iqd'] as num).toInt() * seats.length)}',
          ),
        ],
        if (widget.kind == 'hotels') ...[
          OutlinedButton.icon(
            onPressed: () async {
              final value = await showDateRangePicker(
                context: context,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 730)),
              );
              if (value != null && mounted) setState(() => dates = value);
            },
            icon: const Icon(Icons.date_range),
            label: Text(
              dates == null
                  ? tr('Check-in and check-out')
                  : '${dates!.start.toString().substring(0, 10)} → ${dates!.end.toString().substring(0, 10)}',
            ),
          ),
          _stepper('Rooms', units, (v) => setState(() => units = v), 20),
          _stepper('Guests', guests, (v) => setState(() => guests = v), 100),
          Text('${iqd((r['price_iqd'] as num).toInt())} / ${tr('Night')}'),
        ],
        if (widget.kind == 'jobs') ...[
          Text('${r['city']} · ${tr('${r['employment']}')}'),
          const SizedBox(height: 16),
          KssDocumentPicker(
            appId: widget.appId,
            purpose: 'cv',
            session: widget.session,
            onSelected: (id) => setState(() => document = id),
          ),
        ],
        if (['bus', 'hotels', 'jobs'].contains(widget.kind)) ...[
          const SizedBox(height: 16),
          TextField(
            controller: note,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: tr(widget.kind == 'jobs' ? 'Cover letter' : 'Notes'),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr(
              'Final availability and price are checked when you confirm. Cash payment is arranged with the provider; wallet payment requires a separate confirmation.',
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: busy ? null : book,
            icon: Icon(
              widget.kind == 'jobs' ? Icons.send : Icons.check_circle_outline,
            ),
            label: Text(
              tr(
                busy
                    ? 'Loading'
                    : widget.kind == 'jobs'
                    ? 'Submit application'
                    : 'Confirm booking',
              ),
            ),
          ),
        ] else if (widget.kind == 'airport') ...[
          Text('${r['flight_number']} · ${tr('${r['flight_status']}')}'),
          Text('${tr('Source')}: ${r['source']}'),
        ],
      ],
    );
  }

  Widget _stepper(String label, int value, ValueChanged<int> change, int max) =>
      Row(
        children: [
          Expanded(child: Text(tr(label))),
          IconButton(
            onPressed: value > 1 ? () => change(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text('$value'),
          IconButton(
            onPressed: value < max ? () => change(value + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      );
}

class MiniMap extends StatelessWidget {
  const MiniMap({super.key, required this.lat, required this.lng});
  final double lat, lng;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 220,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: FlutterMap(
        options: MapOptions(initialCenter: LatLng(lat, lng), initialZoom: 14),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.airlinkisp.airlink_isp_os',
          ),
          MarkerLayer(
            markers: [
              Marker(
                point: LatLng(lat, lng),
                child: Icon(
                  Icons.location_on,
                  size: 38,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const Align(
            alignment: Alignment.bottomRight,
            child: ColoredBox(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Text(
                  '© OpenStreetMap',
                  style: TextStyle(color: Colors.black, fontSize: 10),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class KssBookingsPage extends StatefulWidget {
  const KssBookingsPage({
    super.key,
    required this.appId,
    required this.session,
  });
  final String appId;
  final KssSession session;
  @override
  State<KssBookingsPage> createState() => _KssBookingsPageState();
}

class _KssBookingsPageState extends State<KssBookingsPage> {
  List<Map<String, dynamic>> rows = [];
  String? error;
  bool loaded = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 20), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (!widget.session.client.signedIn) return;
    try {
      final data = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/bookings',
        ),
      );
      if (mounted) {
        setState(() {
          rows = [for (final b in data['bookings'] as List? ?? []) kssMap(b)];
          loaded = true;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: KssPageBody(
      children: [
        Text(
          tr('My bookings'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 20),
        if (!widget.session.client.signedIn)
          FilledButton(
            onPressed: () async {
              await widget.session.signIn(context);
              await load();
            },
            child: Text(tr('Sign in to continue')),
          ),
        if (error != null) KssEmpty(error!, retry: load),
        if (loaded && rows.isEmpty)
          KssEmpty(
            tr('No bookings yet.'),
            icon: Icons.confirmation_number_outlined,
          ),
        for (final r in rows)
          Card(
            child: ListTile(
              leading: Icon(
                r['kind'] == 'jobs'
                    ? Icons.work_outline
                    : Icons.confirmation_number_outlined,
              ),
              title: Text(
                kssWords(
                      kssMap(kssMap(r['data'])['resource'])['title'],
                    ).isNotEmpty
                    ? kssWords(kssMap(kssMap(r['data'])['resource'])['title'])
                    : '${r['tracking_number']}',
              ),
              subtitle: Text(
                '${tr('${r['status']}')} · ${miniTime(r['created_at'])}\n${iqd((r['total_iqd'] as num).toInt())}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => miniPush(
                context,
                'Confirmation',
                KssBookingDetail(initial: r, session: widget.session),
              ),
            ),
          ),
      ],
    ),
  );
}

class KssBookingDetail extends StatefulWidget {
  const KssBookingDetail({
    super.key,
    required this.initial,
    required this.session,
  });
  final Map<String, dynamic> initial;
  final KssSession session;
  @override
  State<KssBookingDetail> createState() => _KssBookingDetailState();
}

class _KssBookingDetailState extends State<KssBookingDetail> {
  late Map<String, dynamic> row = widget.initial;
  String? error;
  bool busy = false;
  Timer? timer;
  final paymentKey = miniRequestKey();
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final data = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/reservations/${row['id']}',
        ),
      );
      if (mounted) setState(() => row = data);
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> action(String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr(action == 'pay' ? 'Confirm payment' : 'Cancel booking')),
        content: Text(
          action == 'pay'
              ? iqd((row['total_iqd'] as num).toInt())
              : tr('Cancel this booking? Any wallet payment will be refunded.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Confirm')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.session.client.call(
        '/zos/kss/services/reservations/${row['id']}/$action',
        method: 'POST',
        body: action == 'pay' ? {'idempotency_key': paymentKey} : null,
      );
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = kssMap(row['data']),
        resource = kssMap(data['resource']),
        courier = kssMap(data['courier']);
    return KssPageBody(
      children: [
        Text(
          '${row['tracking_number']}',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(kssWords(resource['title'])),
        const SizedBox(height: 12),
        Chip(label: Text(tr('${row['status']}'))),
        if (row['start_date'] != null)
          Text('${row['start_date']} → ${row['end_date']}'),
        if (data['seats'] != null)
          Text('${tr('Seats')}: ${(data['seats'] as List).join(', ')}'),
        if (resource['departure_at'] != null)
          Text(miniTime(resource['departure_at'])),
        if (row['kind'] == 'delivery') ...[
          Text(
            '${kssMap(data['request'])['pickup']} → ${kssMap(data['request'])['destination']}',
          ),
          if (courier.isNotEmpty) ...[
            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: Text('${courier['name']}'),
              subtitle: Text('${courier['plate']}'),
              trailing: IconButton(
                onPressed: () =>
                    launchUrl(Uri(scheme: 'tel', path: '${courier['phone']}')),
                icon: const Icon(Icons.call),
              ),
            ),
            if (courier['lat'] != null && courier['lng'] != null)
              MiniMap(
                lat: (courier['lat'] as num).toDouble(),
                lng: (courier['lng'] as num).toDouble(),
              )
            else
              Text(tr('Waiting for a current courier location.')),
          ] else
            Text(tr('A courier has not been assigned yet.')),
          if (data['delivered_at'] != null)
            Text('${miniTime(data['delivered_at'])}\n${data['operator_note']}'),
        ],
        const SizedBox(height: 16),
        Text(
          iqd((row['total_iqd'] as num).toInt()),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          tr(
            row['cash_received'] == true
                ? 'Cash receipt recorded by bus staff'
                : row['wallet_paid'] == true
                ? 'Wallet payment received'
                : 'Not paid with KSS Wallet',
          ),
        ),
        const SizedBox(height: 16),
        if (row['status'] != 'cancelled' && row['status'] != 'rejected')
          KssQrBox(
            child: QrImageView(
              data: '${row['qr']}',
              backgroundColor: Colors.white,
            ),
          ),
        if (row['status'] == 'completed' && resource['id'] != null)
          TextButton.icon(
            onPressed: () => miniPush(
              context,
              'Verified reviews',
              KssReviews(
                client: widget.session.client,
                appId: '${row['app_id']}',
                target: '${resource['id']}',
                reference: '${row['id']}',
              ),
            ),
            icon: const Icon(Icons.star_border),
            label: Text(tr('Rate purchase')),
          ),
        TextButton.icon(
          onPressed: () =>
              Clipboard.setData(ClipboardData(text: '${row['qr']}')),
          icon: const Icon(Icons.copy),
          label: Text(tr('Copy confirmation code')),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            if (row['wallet_paid'] != true &&
                row['cash_received'] != true &&
                (row['total_iqd'] as num) > 0 &&
                !['cancelled', 'rejected'].contains(row['status']))
              FilledButton(
                onPressed: busy ? null : () => action('pay'),
                child: Text(tr('Pay with wallet')),
              ),
            if (['confirmed', 'submitted', 'requested'].contains(row['status']))
              OutlinedButton(
                onPressed: busy ? null : () => action('cancel'),
                child: Text(tr('Cancel booking')),
              ),
          ],
        ),
      ],
    );
  }
}

class KssDocumentPicker extends StatefulWidget {
  const KssDocumentPicker({
    super.key,
    required this.appId,
    required this.purpose,
    required this.session,
    required this.onSelected,
  });
  final String appId, purpose;
  final KssSession session;
  final ValueChanged<String> onSelected;
  @override
  State<KssDocumentPicker> createState() => _KssDocumentPickerState();
}

class _KssDocumentPickerState extends State<KssDocumentPicker> {
  List<Map<String, dynamic>> docs = [];
  String? selected, error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!widget.session.client.signedIn) return;
    try {
      final data = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/documents',
        ),
      );
      if (mounted) {
        setState(
          () => docs = [
            for (final d in data['documents'] as List? ?? [])
              if (d['purpose'] == widget.purpose) kssMap(d),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> upload() async {
    if (!await widget.session.signIn(context)) return;
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    if (files.isEmpty || !mounted) return;
    setState(() => busy = true);
    try {
      final bytes = <int>[];
      await for (final chunk in files.first.readAsByteStream()) {
        bytes.addAll(chunk);
        if (bytes.length > 5 * 1024 * 1024) {
          throw const FormatException('File too large');
        }
      }
      final d = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/documents',
          method: 'POST',
          body: {
            'purpose': widget.purpose,
            'name': files.first.name,
            'content_base64': base64Encode(bytes),
          },
        ),
      );
      await load();
      if (mounted) setState(() => selected = '${d['id']}');
      widget.onSelected('${d['id']}');
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? tr('Choose a file up to 5 MB.')
              : miniError(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton.icon(
        onPressed: busy ? null : upload,
        icon: const Icon(Icons.upload_file),
        label: Text(
          tr(widget.purpose == 'cv' ? 'Upload CV' : 'Upload prescription'),
        ),
      ),
      Text(
        tr(
          'Private PDF or image, up to 5 MB. Only authorized staff can review submitted documents.',
        ),
      ),
      if (error != null) Text(error!),
      for (final d in docs)
        ListTile(
          selected: selected == d['id'],
          leading: Icon(
            selected == d['id']
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
          ),
          onTap: () {
            setState(() => selected = '${d['id']}');
            widget.onSelected('${d['id']}');
          },
          title: Text('${d['name']}'),
          subtitle: Text(tr('${d['status']}')),
        ),
    ],
  );
}

class KssProfessionalProfile extends StatefulWidget {
  const KssProfessionalProfile({
    super.key,
    required this.appId,
    required this.session,
  });
  final String appId;
  final KssSession session;
  @override
  State<KssProfessionalProfile> createState() => _KssProfessionalProfileState();
}

class _KssProfessionalProfileState extends State<KssProfessionalProfile> {
  final headline = TextEditingController(),
      bio = TextEditingController(),
      skills = TextEditingController();
  Map<String, dynamic> data = {};
  String? document, message;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    headline.dispose();
    bio.dispose();
    skills.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!widget.session.client.signedIn) return;
    try {
      final d = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/profile',
        ),
      );
      if (mounted) {
        setState(() {
          data = d;
          headline.text = '${d['headline'] ?? ''}';
          bio.text = '${d['bio'] ?? ''}';
          skills.text = (d['skills'] as List? ?? []).join(', ');
          document = d['document_id'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => message = miniError(e));
    }
  }

  Future<void> save() async {
    if (!await widget.session.signIn(context)) return;
    try {
      await widget.session.client.call(
        '/zos/kss/services/${widget.appId}/profile',
        method: 'PUT',
        body: {
          ...data,
          'headline': headline.text,
          'bio': bio.text,
          'skills': skills.text
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(),
          'document_id': document,
        },
      );
      if (mounted) setState(() => message = tr('Saved'));
    } catch (e) {
      if (mounted) setState(() => message = miniError(e));
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      const MiniHero(
        title: 'Professional profile',
        subtitle: 'Introduce yourself to employers',
        illustration: 9,
      ),
      const SizedBox(height: 20),
      TextField(
        controller: headline,
        decoration: InputDecoration(labelText: tr('Professional headline')),
      ),
      TextField(
        controller: bio,
        maxLines: 5,
        decoration: InputDecoration(labelText: tr('About you')),
      ),
      TextField(
        controller: skills,
        decoration: InputDecoration(
          labelText: tr('Skills, separated by commas'),
        ),
      ),
      const SizedBox(height: 16),
      KssDocumentPicker(
        appId: widget.appId,
        purpose: 'cv',
        session: widget.session,
        onSelected: (v) => document = v,
      ),
      if (message != null) Text(message!),
      const SizedBox(height: 20),
      FilledButton(onPressed: save, child: Text(tr('Save'))),
    ],
  );
}

class KssDeliveryPage extends StatefulWidget {
  const KssDeliveryPage({
    super.key,
    required this.appId,
    required this.session,
  });
  final String appId;
  final KssSession session;
  @override
  State<KssDeliveryPage> createState() => _KssDeliveryPageState();
}

class _KssDeliveryPageState extends State<KssDeliveryPage> {
  final fields = {
    for (final k in [
      'pickup',
      'destination',
      'pickup_lat',
      'pickup_lng',
      'destination_lat',
      'destination_lng',
      'weight_kg',
      'note',
    ])
      k: TextEditingController(text: k == 'weight_kg' ? '1' : ''),
  };
  String speed = 'standard', size = 'small', requestKey = miniRequestKey();
  Map<String, dynamic>? quote;
  String? error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> body() => {
    'kind': 'delivery',
    'idempotency_key': requestKey,
    'speed': speed,
    'size': size,
    for (final k in fields.keys)
      k: (k.endsWith('_lat') || k.endsWith('_lng') || k == 'weight_kg')
          ? double.tryParse(fields[k]!.text)
          : fields[k]!.text,
  };
  Future<void> submit(bool book) async {
    if (!await widget.session.signIn(context)) return;
    if (!mounted) return;
    if (book) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Confirm delivery')),
          content: Text(iqd((quote?['total_iqd'] as num? ?? 0).toInt())),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Confirm')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final data = kssMap(
        await widget.session.client.call(
          '/zos/kss/services/${widget.appId}/${book ? 'bookings' : 'delivery/quote'}',
          method: 'POST',
          body: body(),
        ),
      );
      if (mounted) {
        if (book) {
          requestKey = miniRequestKey();
          await miniPush(
            context,
            'Confirmation',
            KssBookingDetail(initial: data, session: widget.session),
          );
        } else {
          setState(() => quote = data);
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      const MiniHero(
        title: 'Send a parcel',
        subtitle: 'Door to door, with tracking',
        illustration: 2,
      ),
      const SizedBox(height: 20),
      for (final k in ['pickup', 'destination']) ...[
        TextField(
          controller: fields[k],
          onChanged: (_) => setState(() => quote = null),
          decoration: InputDecoration(
            labelText: tr(
              k == 'pickup' ? 'Pickup address' : 'Delivery address',
            ),
            prefixIcon: Icon(
              k == 'pickup' ? Icons.trip_origin : Icons.location_on_outlined,
            ),
          ),
        ),
        const SizedBox(height: 10),
        MiniLocationPicker(
          label: tr(k == 'pickup' ? 'Pickup address' : 'Delivery address'),
          onChanged: (point) => setState(() {
            fields['${k}_lat']!.text = '${point.latitude}';
            fields['${k}_lng']!.text = '${point.longitude}';
            quote = null;
          }),
        ),
        const SizedBox(height: 16),
      ],
      TextField(
        controller: fields['weight_kg'],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() => quote = null),
        decoration: InputDecoration(labelText: tr('Weight (kg)')),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: size,
        decoration: InputDecoration(labelText: tr('Package size')),
        items: [
          for (final x in ['small', 'medium', 'large'])
            DropdownMenuItem(value: x, child: Text(tr(x))),
        ],
        onChanged: (v) => setState(() {
          size = v!;
          quote = null;
        }),
      ),
      const SizedBox(height: 16),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'standard', label: Text(tr('Standard'))),
          ButtonSegment(value: 'express', label: Text(tr('Express'))),
        ],
        selected: {speed},
        onSelectionChanged: (v) => setState(() {
          speed = v.first;
          quote = null;
        }),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: fields['note'],
        maxLines: 3,
        decoration: InputDecoration(labelText: tr('Delivery instructions')),
      ),
      if (error != null) Text(error!),
      const SizedBox(height: 20),
      if (quote != null) ...[
        Text(
          iqd((quote!['total_iqd'] as num).toInt()),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        Text(
          '${quote!['distance_km']} km · ${tr('Straight-line distance tariff')}',
        ),
        const SizedBox(height: 16),
      ],
      FilledButton.icon(
        onPressed: busy ? null : () => submit(quote != null),
        icon: const Icon(Icons.local_shipping),
        label: Text(tr(quote == null ? 'Calculate price' : 'Confirm delivery')),
      ),
    ],
  );
}

class KssReviews extends StatefulWidget {
  const KssReviews({
    super.key,
    required this.client,
    required this.appId,
    required this.target,
    this.reference,
  });
  final ZosClient client;
  final String appId, target;
  final String? reference;
  @override
  State<KssReviews> createState() => _KssReviewsState();
}

class _KssReviewsState extends State<KssReviews> {
  num? average;
  int reviewCount = 0;
  List<Map<String, dynamic>> rows = [];
  final text = TextEditingController();
  int stars = 5;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call(
        '/zos/kss/services/${widget.appId}/reviews/${widget.target}',
      );
      if (mounted) {
        setState(() {
          rows = [for (final r in data['reviews'] as List? ?? []) kssMap(r)];
          average = data['rating'] as num?;
          reviewCount = (data['review_count'] as num?)?.toInt() ?? rows.length;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    }
  }

  Future<void> submit() async {
    setState(() => busy = true);
    try {
      await widget.client.call(
        '/zos/kss/services/${widget.appId}/reviews',
        method: 'POST',
        body: {
          'reference': widget.reference,
          'target': widget.target,
          'rating': stars,
          'text': text.text,
        },
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => error = miniError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => KssPageBody(
    children: [
      Text(
        tr('Verified reviews'),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      if (average != null)
        Text(
          '★ ${average!.toStringAsFixed(1)} / 5 · $reviewCount ${tr('Verified reviews')}',
        ),
      if (rows.isEmpty) Text(tr('No reviews yet.')),
      for (final r in rows)
        Card(
          child: ListTile(
            title: Text('★ ${r['rating']}'),
            subtitle: Text('${r['text']}\n${miniTime(r['created_at'])}'),
          ),
        ),
      if (widget.reference != null) ...[
        Wrap(
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                tooltip: '$i',
                onPressed: () => setState(() => stars = i),
                icon: Icon(
                  i <= stars ? Icons.star : Icons.star_border,
                  color: Colors.amber,
                ),
              ),
          ],
        ),
        TextField(
          controller: text,
          maxLength: 1000,
          maxLines: 4,
          decoration: InputDecoration(labelText: tr('Your review')),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(tr('Submit review')),
        ),
      ],
      if (error != null) Text(error!),
    ],
  );
}

class MiniLocationPicker extends StatefulWidget {
  const MiniLocationPicker({
    super.key,
    required this.label,
    required this.onChanged,
  });
  final String label;
  final ValueChanged<LatLng> onChanged;
  @override
  State<MiniLocationPicker> createState() => _MiniLocationPickerState();
}

class _MiniLocationPickerState extends State<MiniLocationPicker> {
  final controller = MapController();
  LatLng? point;
  String? error;
  bool locating = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void choose(LatLng value) {
    setState(() => point = value);
    widget.onChanged(value);
  }

  Future<void> locate() async {
    setState(() => locating = true);
    try {
      final fix = await watchPosition().first.timeout(
        const Duration(seconds: 20),
      );
      if (mounted) {
        final p = LatLng(fix.lat, fix.lng);
        choose(p);
        controller.move(p, 16);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error = tr('Allow location access to use your current location.'),
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(tr('Tap the map to choose a location'))),
          IconButton(
            tooltip: tr('Use my location'),
            onPressed: locating ? null : locate,
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      if (error != null) Text(error!),
      SizedBox(
        height: 230,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: FlutterMap(
            mapController: controller,
            options: MapOptions(
              initialCenter: const LatLng(37.1436, 42.6820),
              initialZoom: 13,
              onTap: (_, p) => choose(p),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.airlinkisp.airlink_isp_os',
              ),
              if (point != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point!,
                      child: Icon(
                        Icons.location_on,
                        color: Theme.of(context).colorScheme.primary,
                        size: 38,
                      ),
                    ),
                  ],
                ),
              const Align(
                alignment: Alignment.bottomRight,
                child: ColoredBox(
                  color: Colors.white,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(6, 4, 14, 10),
                    child: Text(
                      '© OpenStreetMap',
                      style: TextStyle(color: Colors.black, fontSize: 10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
