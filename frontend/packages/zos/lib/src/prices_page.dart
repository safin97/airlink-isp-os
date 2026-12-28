import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bus_prices_page.dart';
import 'live_feed.dart';
import 'orders_page.dart' show money;
import 'strings.dart';
import 'frame.dart';
import 'theme.dart';

const _fieldLine = Color(0xFF7D8891);
const _maxPrice = 10000000;

/// The price rule: the customer pays the bigger of
/// start price + km x price per km, or the minimum price.
/// The ZOS server uses the same rule for every order.
int tripPrice(double km, int start, int perKm, int minimum) {
  final sum = start + (km * perKm).round();
  return sum > minimum ? sum : minimum;
}

/// Taxi pricing and separate fares for bus lines.
class PricesPage extends StatefulWidget {
  const PricesPage({super.key, required this.call, this.canEdit = true});
  final ZosCall call;

  /// False for an account that may only see prices.
  final bool canEdit;

  @override
  State<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends State<PricesPage> {
  bool buses = false;
  bool openedBuses = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        child: SegmentedButton<bool>(
          segments: [
            ButtonSegment(
              value: false,
              icon: const Icon(Icons.local_taxi),
              label: Text(
                context.zos('taxiPricesTab'),
                key: const ValueKey('zos-prices-taxi-tab'),
              ),
            ),
            ButtonSegment(
              value: true,
              icon: const Icon(Icons.directions_bus),
              label: Text(
                context.zos('busPricesTab'),
                key: const ValueKey('zos-prices-bus-tab'),
              ),
            ),
          ],
          selected: {buses},
          onSelectionChanged: (value) => setState(() {
            buses = value.first;
            openedBuses = openedBuses || buses;
          }),
        ),
      ),
      Expanded(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: buses,
              child: _TaxiPricesPanel(
                call: widget.call,
                canEdit: widget.canEdit,
              ),
            ),
            if (openedBuses)
              Offstage(
                offstage: !buses,
                child: BusPricesPanel(
                  call: widget.call,
                  canEdit: widget.canEdit,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _TaxiPricesPanel extends StatefulWidget {
  const _TaxiPricesPanel({required this.call, required this.canEdit});
  final ZosCall call;
  final bool canEdit;

  @override
  State<_TaxiPricesPanel> createState() => _TaxiPricesPanelState();
}

class _TaxiPricesPanelState extends State<_TaxiPricesPanel> {
  final form = GlobalKey<FormState>();
  final start = TextEditingController();
  final perKm = TextEditingController();
  final minimum = TextEditingController();
  final currency = TextEditingController();
  Map<String, Object?>? saved;
  bool loading = true;
  bool saving = false;
  bool justSaved = false;
  Object? error;
  double km = 6;

  @override
  void initState() {
    super.initState();
    for (final field in [start, perKm, minimum, currency]) {
      field.addListener(changed);
    }
    load();
  }

  @override
  void dispose() {
    for (final field in [start, perKm, minimum, currency]) {
      field.dispose();
    }
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    setState(() => justSaved = justSaved && !edited);
  }

  void fill(Map data) {
    saved = {
      'start_price': data['start_price'],
      'per_km': data['per_km'],
      'minimum': data['minimum'],
      'currency': data['currency'],
    };
    start.text = '${data['start_price'] ?? ''}';
    perKm.text = '${data['per_km'] ?? ''}';
    minimum.text = '${data['minimum'] ?? ''}';
    currency.text = '${data['currency'] ?? ''}';
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.call('/zos/prices');
      if (!mounted) return;
      setState(() {
        if (data is Map) fill(data);
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          loading = false;
        });
      }
    }
  }

  static int? whole(String text) {
    final value = int.tryParse(text.trim().replaceAll(',', ''));
    return value == null || value < 0 || value > _maxPrice ? null : value;
  }

  Map<String, Object?> get current => {
    'start_price': whole(start.text),
    'per_km': whole(perKm.text),
    'minimum': whole(minimum.text),
    'currency': currency.text.trim(),
  };

  bool get edited {
    final now = current;
    return saved != null && now.keys.any((k) => '${now[k]}' != '${saved![k]}');
  }

  Future<void> save() async {
    if (!(form.currentState?.validate() ?? false)) return;
    setState(() => saving = true);
    try {
      final data = await widget.call(
        '/zos/prices',
        method: 'PUT',
        body: current,
      );
      if (!mounted) return;
      setState(() {
        if (data is Map) fill(data);
        justSaved = true;
      });
    } catch (e) {
      if (mounted) {
        final message = zosActionReason(context, e);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: ZosText('${context.zos('saveFailed')}: $message')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Center(child: Text(context.zos('connecting')));
    }
    if (saved == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.zos('pricesOffline'),
              key: const ValueKey('zos-prices-offline'),
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const ValueKey('zos-prices-retry'),
              onPressed: load,
              child: Text(context.zos('tryAgain')),
            ),
          ],
        ),
      );
    }
    final fields = Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.zos('taxiPrices'),
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 24),
          _PriceField(
            fieldKey: 'start',
            label: context.zos('startPrice'),
            hint: context.zos('startHint'),
            controller: start,
            enabled: !saving && widget.canEdit,
          ),
          _PriceField(
            fieldKey: 'per-km',
            label: context.zos('perKm'),
            hint: context.zos('perKmHint'),
            controller: perKm,
            enabled: !saving && widget.canEdit,
          ),
          _PriceField(
            fieldKey: 'minimum',
            label: context.zos('minimum'),
            hint: context.zos('minimumHint'),
            controller: minimum,
            enabled: !saving && widget.canEdit,
          ),
          _PriceField(
            fieldKey: 'currency',
            label: context.zos('currency'),
            hint: context.zos('currencyHint'),
            controller: currency,
            enabled: !saving && widget.canEdit,
            number: false,
          ),
          const SizedBox(height: 20),
          if (!widget.canEdit)
            Text(
              context.zos('viewOnlyPrices'),
              key: const ValueKey('zos-prices-view-only'),
              style: TextStyle(fontSize: 16, color: context.zosMuted),
            )
          else
            Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: const ValueKey('zos-prices-save'),
                  onPressed: saving ? null : save,
                  style: FilledButton.styleFrom(
                    backgroundColor: ZosColors.yellow,
                    foregroundColor: ZosColors.black,
                    minimumSize: const Size(0, 56),
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(context.zos('savePrices')),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    justSaved
                        ? context.zos('pricesSaved')
                        : edited
                        ? context.zos('notSaved')
                        : '',
                    key: const ValueKey('zos-prices-status'),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: edited ? context.zosMuted : context.zosInk,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
    final calculator = _TestTrip(
      km: km,
      onKm: (value) => setState(() => km = value),
      start: whole(start.text) ?? 0,
      perKm: whole(perKm.text) ?? 0,
      minimum: whole(minimum.text) ?? 0,
      currency: currency.text.trim(),
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= 1050) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
                  child: fields,
                ),
              ),
              SizedBox(
                width: 440,
                child: ColoredBox(
                  color: context.zosGround,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    child: calculator,
                  ),
                ),
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          children: [
            fields,
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: context.zosGround,
                borderRadius: BorderRadius.circular(16),
              ),
              child: calculator,
            ),
          ],
        );
      },
    );
  }
}

class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.fieldKey,
    required this.label,
    required this.hint,
    required this.controller,
    required this.enabled,
    this.number = true,
  });

  final String fieldKey;
  final String label;
  final String hint;
  final TextEditingController controller;
  final bool enabled;
  final bool number;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 18),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.zosLine)),
    ),
    child: Wrap(
      spacing: 24,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 280,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(hint, style: TextStyle(color: context.zosMuted)),
            ],
          ),
        ),
        SizedBox(
          width: 220,
          child: Semantics(
            label: label,
            hint: hint,
            child: TextFormField(
              errorBuilder: zosValidationError,
              key: ValueKey('zos-price-$fieldKey'),
              controller: controller,
              enabled: enabled,
              keyboardType: number ? TextInputType.number : TextInputType.text,
              inputFormatters: number
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : [LengthLimitingTextInputFormatter(8)],
              textDirection: number ? TextDirection.ltr : null,
              validator: (value) {
                if (!number) {
                  return (value ?? '').trim().isEmpty
                      ? context.zos('required')
                      : null;
                }
                return _TaxiPricesPanelState.whole(value ?? '') == null
                    ? context.zos('wholeNumber')
                    : null;
              },
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                errorMaxLines: 3,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _fieldLine, width: 2),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.zosInk, width: 2),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _TestTrip extends StatelessWidget {
  const _TestTrip({
    required this.km,
    required this.onKm,
    required this.start,
    required this.perKm,
    required this.minimum,
    required this.currency,
  });

  final double km;
  final ValueChanged<double> onKm;
  final int start;
  final int perKm;
  final int minimum;
  final String currency;

  String cash(int value) =>
      currency.isEmpty ? money(value) : '${money(value)} $currency';

  @override
  Widget build(BuildContext context) {
    final road = (km * perKm).round();
    final sum = start + road;
    final total = tripPrice(km, start, perKm, minimum);
    final kmText = km.round().toString();
    Widget line(String label, String value, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 18))),
          Text(
            value,
            key: key,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 18),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.zos('testTrip'),
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        Text(
          context.zos('distance').replaceAll('{km}', kmText),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        Slider(
          key: const ValueKey('zos-test-km'),
          value: km,
          min: 1,
          max: 30,
          divisions: 29,
          label: '$kmText ${context.zos('km')}',
          activeColor: Theme.of(context).colorScheme.primary,
          onChanged: (value) => onKm(value.roundToDouble()),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: context.zosSurface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line(context.zos('startPrice'), cash(start)),
              line('$kmText ${context.zos('km')} × ${cash(perKm)}', cash(road)),
              Divider(color: context.zosLine, height: 20),
              line(context.zos('sum'), cash(sum)),
              line(context.zos('minimum'), cash(minimum)),
              Divider(color: context.zosInk, thickness: 2, height: 24),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(
                    context.zos('customerPays'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    cash(total),
                    key: const ValueKey('zos-test-total'),
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                context.zos(sum < minimum ? 'shortTrip' : 'fullSum'),
                style: TextStyle(color: context.zosMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          context.zos('otherTrips'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        for (final distance in const [1, 3, 10, 20])
          Container(
            key: ValueKey('zos-other-trip-$distance'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.zosLine)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 70,
                  child: Text(
                    '$distance ${context.zos('km')}',
                    style: const TextStyle(fontSize: 18),
                  ),
                ),
                Expanded(
                  child: Text(
                    start + distance * perKm < minimum
                        ? context.zos('minimumPrice')
                        : '',
                    style: TextStyle(fontSize: 16, color: context.zosMuted),
                  ),
                ),
                Text(
                  cash(tripPrice(distance.toDouble(), start, perKm, minimum)),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
