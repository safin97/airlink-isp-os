import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'frame.dart';
import 'live_feed.dart';
import 'orders_page.dart' show money;
import 'strings.dart';
import 'theme.dart';

/// One fixed passenger fare per line, shared by its going and return trips.
class BusPricesPanel extends StatefulWidget {
  const BusPricesPanel({super.key, required this.call, required this.canEdit});
  final ZosCall call;
  final bool canEdit;

  @override
  State<BusPricesPanel> createState() => _BusPricesPanelState();
}

class _BusPricesPanelState extends State<BusPricesPanel> {
  List<Map<String, dynamic>> lines = [];
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.call('/zos/bus-prices');
      if (!mounted) return;
      setState(() {
        lines = [
          for (final row
              in data is Map && data['lines'] is List
                  ? data['lines'] as List
                  : const [])
            if (row is Map && row['id'] is num) Map<String, dynamic>.from(row),
        ];
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
    children: [
      Text(
        context.zos('busPrices'),
        style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        context.zos('busPricesNote'),
        style: const TextStyle(fontSize: 16, color: ZosColors.muted),
      ),
      if (!widget.canEdit)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            context.zos('viewOnlyPrices'),
            key: const ValueKey('zos-bus-prices-view-only'),
          ),
        ),
      const SizedBox(height: 20),
      if (loading) Text(context.zos('connecting')),
      if (error != null) ...[
        ZosNotice(zosReason(context, error!), error: true),
        TextButton(
          key: const ValueKey('zos-bus-prices-retry'),
          onPressed: load,
          child: Text(context.zos('tryAgain')),
        ),
      ],
      if (!loading && error == null && lines.isEmpty)
        Text(context.zos('busPricesNoLines')),
      for (final line in lines)
        _BusFareCard(
          key: ValueKey('zos-bus-fare-card-${line['id']}'),
          line: line,
          call: widget.call,
          canEdit: widget.canEdit,
        ),
    ],
  );
}

class _BusFareCard extends StatefulWidget {
  const _BusFareCard({
    super.key,
    required this.line,
    required this.call,
    required this.canEdit,
  });
  final Map<String, dynamic> line;
  final ZosCall call;
  final bool canEdit;

  @override
  State<_BusFareCard> createState() => _BusFareCardState();
}

class _BusFareCardState extends State<_BusFareCard>
    with AutomaticKeepAliveClientMixin {
  final form = GlobalKey<FormState>();
  late int? savedFare = (widget.line['fare'] as num?)?.toInt();
  late String savedCurrency = '${widget.line['currency'] ?? 'IQD'}';
  late final fare = TextEditingController(text: savedFare?.toString() ?? '');
  late final currency = TextEditingController(text: savedCurrency);
  bool saving = false;
  bool justSaved = false;
  String? problem;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    fare.dispose();
    currency.dispose();
    super.dispose();
  }

  bool get edited =>
      fare.text.trim() != (savedFare?.toString() ?? '') ||
      currency.text.trim() != savedCurrency;

  Future<void> save() async {
    if (!widget.canEdit ||
        saving ||
        !(form.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      saving = true;
      problem = null;
      justSaved = false;
    });
    try {
      final data = await widget.call(
        '/zos/bus-prices/${widget.line['id']}',
        method: 'PUT',
        body: {
          'fare': fare.text.trim().isEmpty ? null : int.parse(fare.text.trim()),
          'currency': currency.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        savedFare = (data['fare'] as num?)?.toInt();
        savedCurrency = '${data['currency']}';
        fare.text = savedFare?.toString() ?? '';
        currency.text = savedCurrency;
        justSaved = true;
      });
    } catch (e) {
      if (mounted) setState(() => problem = zosReason(context, e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void changed(String _) => setState(() {
    justSaved = false;
    problem = null;
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final id = widget.line['id'];
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: ZosColors.white,
        border: Border.all(color: ZosColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.line['name']}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            if (widget.line['status'] == 'stopped')
              Text(
                context.zos('stopped'),
                style: const TextStyle(color: ZosColors.muted),
              ),
            const SizedBox(height: 6),
            Text(
              savedFare == null
                  ? context.zos('busFareUnset')
                  : context
                        .zos('busFareEach')
                        .replaceAll(
                          '{fare}',
                          '${money(savedFare!)} $savedCurrency',
                        ),
              key: ValueKey('zos-bus-fare-saved-$id'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: 240,
                  child: TextFormField(
                    errorBuilder: zosValidationError,
                    key: ValueKey('zos-bus-fare-$id'),
                    controller: fare,
                    enabled: widget.canEdit && !saving,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: context.zos('busFareAmount'),
                      border: const OutlineInputBorder(),
                      helperText: context.zos('busFareBlank'),
                      helperMaxLines: 2,
                      errorMaxLines: 3,
                    ),
                    onChanged: changed,
                    validator: (text) {
                      final raw = (text ?? '').trim();
                      if (raw.isEmpty) return null;
                      final value = int.tryParse(raw);
                      return value == null || value < 0 || value > 10000000
                          ? context.zos('wholeNumber')
                          : null;
                    },
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextFormField(
                    errorBuilder: zosValidationError,
                    key: ValueKey('zos-bus-currency-$id'),
                    controller: currency,
                    enabled: widget.canEdit && !saving,
                    inputFormatters: [LengthLimitingTextInputFormatter(8)],
                    decoration: InputDecoration(
                      labelText: context.zos('currency'),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: changed,
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? context.zos('required')
                        : null,
                  ),
                ),
              ],
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ZosNotice(problem!, error: true),
              ),
            if (widget.canEdit) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    key: ValueKey('zos-bus-fare-save-$id'),
                    onPressed: saving ? null : save,
                    style: FilledButton.styleFrom(
                      backgroundColor: ZosColors.yellow,
                      foregroundColor: ZosColors.black,
                    ),
                    child: Text(context.zos('saveBusFare')),
                  ),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      justSaved
                          ? context.zos('busFareSaved')
                          : edited
                          ? context.zos('busFareNotSaved')
                          : '',
                      key: ValueKey('zos-bus-fare-status-$id'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
