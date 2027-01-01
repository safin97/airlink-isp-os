import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_flights.dart' show iqd;

/// Public result times are airport-local; published office times retain offsets.
String flightTime(Object? value) {
  final raw = '${value ?? ''}';
  if (DateTime.tryParse(raw) == null || raw.length < 16) return '—';
  final offset = RegExp(r'(Z|[+-]\d{2}:\d{2})$').firstMatch(raw)?.group(0);
  final zone = offset == null
      ? tr('Airport local time')
      : 'UTC${offset == 'Z' ? '+00:00' : offset}';
  return '${raw.substring(0, 10)} · ${raw.substring(11, 16)} $zone';
}

String flightCabin(Object? value) => switch (value) {
  'business' => 'Business',
  'first' => 'First',
  'premium_economy' => 'Premium economy',
  _ => 'Economy',
};

class KssFlightCard extends StatelessWidget {
  const KssFlightCard({
    super.key,
    required this.flight,
    this.selected = false,
    this.onSelect,
  });
  final Map<String, dynamic> flight;
  final bool selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final f = flight;
    final google = f['source_kind'] == 'google-flights';
    final departure = DateTime.tryParse('${f['departure_at']}');
    final arrival = DateTime.tryParse('${f['arrival_at']}');
    final minutes =
        (f['duration_minutes'] as num?)?.toInt() ??
        (departure != null && arrival != null
            ? arrival.difference(departure).inMinutes
            : null);
    final airline = '${f['airline'] ?? ''}'.isNotEmpty
        ? '${f['airline']}'
        : '${(f['title'] as Map?)?['en'] ?? ''}';
    final price = (f['price_iqd'] as num?)?.toInt() ?? 0;
    final colors = Theme.of(context).colorScheme;
    Widget detail(String label, Object? value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        '${tr(label)}: ${value == null || '$value'.isEmpty ? tr('Ask the office') : value}',
      ),
    );
    return Card(
      key: ValueKey('flight-card-${f['id']}'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.flight_takeoff, color: colors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '$airline · ${f['flight_number'] ?? ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (selected) Icon(Icons.check_circle, color: colors.primary),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${f['origin']} → ${f['destination']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            detail('Departure time', flightTime(f['departure_at'])),
            detail('Arrival time', flightTime(f['arrival_at'])),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(tr(flightCabin(f['cabin']))),
                Text('${tr('Stops')}: ${f['stops'] ?? 0}'),
                if (minutes != null && minutes > 0)
                  Text('${tr('Duration')}: ${minutes ~/ 60}h ${minutes % 60}m'),
                if (!google) Text(tr('${f['flight_status'] ?? 'scheduled'}')),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              google
                  ? f['fare_amount'] == null
                        ? tr('Request a fare')
                        : '${(f['fare_amount'] as num).toStringAsFixed(2)} USD · ${tr(f['fare_scope'] == 'round_trip' ? 'Round-trip estimate' : 'One-way estimate')}'
                  : price > 0
                  ? '${iqd(price)} · ${tr('Indicative fare per passenger')}'
                  : tr('Request a fare'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.primary,
              ),
            ),
            if (google) ...[
              const SizedBox(height: 6),
              Text(tr('Google Flights via SerpApi')),
              Text(
                tr(
                  'The manager confirms the final total in IQD before payment.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(tr('Flight details')),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!google) ...[
                        detail('Baggage', f['baggage']),
                        detail('Fare rules', f['fare_rules']),
                      ],
                      detail('Verified source', f['source']),
                      Text(
                        tr(
                          google
                              ? 'Times are local to each airport.'
                              : 'Times use the displayed UTC offset.',
                        ),
                      ),
                      if (google) ...[
                        detail('Retrieved', flightTime(f['retrieved_at'])),
                        for (final segment in f['segments'] as List? ?? []) ...[
                          const Divider(),
                          Text(
                            '${segment['airline']} · ${segment['flight_number']}',
                          ),
                          Text(
                            '${segment['origin']} → ${segment['destination']}',
                          ),
                          Text(flightTime(segment['departure_at'])),
                          Text(flightTime(segment['arrival_at'])),
                          if ('${segment['aircraft'] ?? ''}'.isNotEmpty)
                            Text('${segment['aircraft']}'),
                          for (final line in segment['details'] as List? ?? [])
                            Text('$line'),
                        ],
                        for (final stop in f['layovers'] as List? ?? [])
                          Text(
                            '${tr('Layover')}: ${stop['airport']} (${stop['code']}) · ${stop['duration_minutes']} ${tr('minutes')}',
                          ),
                        for (final line in f['extensions'] as List? ?? [])
                          Text('$line'),
                        Text(
                          tr(
                            'Ask the manager to confirm baggage and change or cancellation conditions.',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
            if (onSelect != null)
              FilledButton.icon(
                key: ValueKey('select-flight-${f['id']}'),
                onPressed: onSelect,
                icon: Icon(selected ? Icons.check : Icons.add),
                label: Text(tr(selected ? 'Selected' : 'Select flight')),
              ),
          ],
        ),
      ),
    );
  }
}

class KssFlightSearch extends StatefulWidget {
  const KssFlightSearch({
    super.key,
    required this.client,
    required this.appId,
    required this.trip,
    required this.onBack,
    required this.onRequest,
    required this.onSelected,
  });
  final ZosClient client;
  final String appId;
  final Map<String, dynamic> trip;
  final VoidCallback onBack, onRequest;
  final void Function(Map<String, dynamic>, Map<String, dynamic>?) onSelected;
  @override
  State<KssFlightSearch> createState() => _KssFlightSearchState();
}

class _KssFlightSearchState extends State<KssFlightSearch> {
  bool busy = true, returning = false, googleResults = false;
  String? error, returnError;
  String sort = 'departure', source = 'google';
  int generation = 0;
  List<Map<String, dynamic>> outbound = [], inbound = [];
  Map<String, dynamic>? selectedOut, selectedIn;
  bool get round => widget.trip['return_date'] != null;
  @override
  void initState() {
    super.initState();
    load();
  }

  String reason(Object e) =>
      tr(e is ZosError ? e.message : 'Something went wrong. Try again.');

  Future<void> load() async {
    final current = ++generation;
    setState(() {
      busy = true;
      error = null;
      selectedOut = null;
      selectedIn = null;
      returning = false;
      returnError = null;
    });
    try {
      final result = await widget.client.call(
        '/zos/kss/flights/search',
        method: 'POST',
        body: {'app_id': widget.appId, 'trip': widget.trip, 'source': source},
      );
      if (!mounted || current != generation) return;
      googleResults = result['source'] == 'google-flights';
      outbound = [
        for (final f in result['outbound'] as List)
          Map<String, dynamic>.from(f as Map),
      ];
      inbound = [
        for (final f in result['inbound'] as List)
          Map<String, dynamic>.from(f as Map),
      ];
    } catch (e) {
      if (mounted && current == generation) error = reason(e);
    } finally {
      if (mounted && current == generation) setState(() => busy = false);
    }
  }

  Future<void> loadReturn(Map<String, dynamic> flight) async {
    final current = ++generation;
    setState(() {
      selectedOut = flight;
      selectedIn = null;
      inbound = [];
      returning = true;
      returnError = null;
    });
    try {
      final result = await widget.client.call(
        '/zos/kss/flights/search',
        method: 'POST',
        body: {
          'app_id': widget.appId,
          'trip': widget.trip,
          'source': 'google',
          'outbound_token': flight['offer_token'],
        },
      );
      if (!mounted || current != generation) return;
      inbound = [
        for (final f in result['inbound'] as List)
          Map<String, dynamic>.from(f as Map),
      ];
    } catch (e) {
      if (mounted && current == generation) returnError = reason(e);
    } finally {
      if (mounted && current == generation) setState(() => returning = false);
    }
  }

  List<Map<String, dynamic>> sorted(List<Map<String, dynamic>> rows) {
    final result = [...rows];
    result.sort((a, b) {
      if (sort == 'price') {
        num fare(Map<String, dynamic> f) =>
            (f['fare_amount'] ?? f['price_iqd'] ?? 0) > 0
            ? (f['fare_amount'] ?? f['price_iqd']) as num
            : double.infinity;
        return fare(a).compareTo(fare(b));
      }
      return DateTime.parse(
        '${a['departure_at']}',
      ).compareTo(DateTime.parse('${b['departure_at']}'));
    });
    return result;
  }

  Widget leg(String title, List<Map<String, dynamic>> rows, bool back) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '${tr(title)} · ${rows.length}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(
                  googleResults
                      ? 'No Google Flights results match this search.'
                      : 'No published flights match this search.',
                ),
              ),
            ),
          for (final row in sorted(rows))
            KssFlightCard(
              flight: row,
              selected: (back ? selectedIn : selectedOut)?['id'] == row['id'],
              onSelect: () {
                if (!back && round && googleResults) {
                  loadReturn(row);
                  return;
                }
                setState(() {
                  if (back) {
                    selectedIn = row;
                  } else {
                    selectedOut = row;
                  }
                });
              },
            ),
        ],
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
          label: Text(tr('Change search')),
        ),
      ),
      Text(
        '${widget.trip['origin']} → ${widget.trip['destination']}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(
        '${widget.trip['departure_date']}${round ? ' ↔ ${widget.trip['return_date']}' : ''}',
      ),
      const SizedBox(height: 12),
      Text(
        tr(
          source == 'google'
              ? 'Google Flights estimates stay inside AL Flight Ticket. Request your ticket from the manager.'
              : 'Published by your KSS office. Availability and final fares are confirmed before payment.',
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          for (final entry in {
            'google': 'Google Flights',
            'office': 'Office schedules',
          }.entries)
            ChoiceChip(
              label: Text(tr(entry.value)),
              selected: source == entry.key,
              onSelected: busy
                  ? null
                  : (value) {
                      if (value && source != entry.key) {
                        source = entry.key;
                        load();
                      }
                    },
            ),
        ],
      ),
      const SizedBox(height: 16),
      if (busy)
        const Center(child: CircularProgressIndicator())
      else if (error != null) ...[
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        OutlinedButton(onPressed: load, child: Text(tr('Try again'))),
      ] else ...[
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: sort,
          decoration: InputDecoration(labelText: tr('Sort flights')),
          items: [
            DropdownMenuItem(
              value: 'departure',
              child: Text(tr('Earliest departure')),
            ),
            DropdownMenuItem(value: 'price', child: Text(tr('Lowest fare'))),
          ],
          onChanged: (v) => setState(() => sort = v!),
        ),
        leg('Outbound flight', outbound, false),
        if (round) ...[
          if (googleResults && selectedOut == null)
            Text(
              tr('Select an outbound flight to see matching return flights.'),
            )
          else if (returning)
            const Center(child: CircularProgressIndicator())
          else if (returnError != null) ...[
            Text(
              returnError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            TextButton(
              onPressed: () => loadReturn(selectedOut!),
              child: Text(tr('Try again')),
            ),
          ] else
            leg('Return flight', inbound, true),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('kss-flights-continue'),
          onPressed: selectedOut != null && (!round || selectedIn != null)
              ? () => widget.onSelected(selectedOut!, selectedIn)
              : null,
          icon: const Icon(Icons.airplane_ticket_outlined),
          label: Text(tr('Request from manager')),
        ),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: widget.onRequest,
        icon: const Icon(Icons.support_agent),
        label: Text(tr('Ask the office to find a flight')),
      ),
    ],
  );
}
