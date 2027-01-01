import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'client.dart';
import 'strings.dart';

class ZosBusTickets extends StatefulWidget {
  const ZosBusTickets({super.key, required this.client});
  final ZosClient client;
  @override
  State<ZosBusTickets> createState() => _ZosBusTicketsState();
}

class _ZosBusTicketsState extends State<ZosBusTickets> {
  final code = TextEditingController();
  Map<String, dynamic>? ticket;
  List<dynamic> departures = [];
  String? error, verifiedCode;
  bool busy = false, cash = false;
  @override
  void initState() {
    super.initState();
    loadDepartures();
  }

  Future<void> loadDepartures() async {
    try {
      final result = await widget.client.call('/zos/kss/bus/departures');
      if (mounted) setState(() => departures = result['departures'] as List);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> lookup() async {
    if (busy || code.text.trim().isEmpty) return;
    final submitted = code.text.trim();
    setState(() {
      busy = true;
      error = null;
      ticket = null;
      cash = false;
    });
    try {
      final result = await widget.client.call(
        '/zos/kss/bus/tickets/lookup',
        method: 'POST',
        body: {'code': submitted},
      );
      if (mounted) {
        setState(() {
          ticket = Map<String, dynamic>.from(result);
          verifiedCode = submitted;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> board() async {
    if (busy || ticket == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.client.call(
        '/zos/kss/bus/tickets/check-in',
        method: 'POST',
        body: {
          'code': verifiedCode,
          'version': ticket!['version'],
          'cash_received': cash,
        },
      );
      if (mounted) setState(() => ticket = Map<String, dynamic>.from(result));
    } catch (e) {
      // Never keep an actionable stale preview after a rejected boarding attempt.
      if (mounted) {
        setState(() {
          error = '$e';
          ticket = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scan() async {
    final result = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const _TicketScanner()));
    if (result != null && mounted) {
      code.text = result;
      await lookup();
    }
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  String when(dynamic raw) =>
      DateTime.tryParse('$raw')?.toLocal().toString().substring(0, 16) ??
      '$raw';
  @override
  Widget build(BuildContext context) {
    final row = ticket;
    final cashDue =
        row != null &&
        row['wallet_paid'] != true &&
        row['cash_received'] != true &&
        (row['total_iqd'] as num) > 0;
    return Scaffold(
      appBar: AppBar(title: Text(context.zos('busTickets'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(context.zos('busTicketReviewNote')),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy ? null : scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(context.zos('scanBusTicket')),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('bus-ticket-code'),
                controller: code,
                enabled: !busy,
                decoration: InputDecoration(
                  labelText: context.zos('ticketQrText'),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (ticket != null) {
                    setState(() {
                      ticket = null;
                      verifiedCode = null;
                      cash = false;
                    });
                  }
                },
                onSubmitted: (_) => lookup(),
              ),
              TextButton(
                onPressed: busy ? null : lookup,
                child: Text(context.zos('checkBusTicket')),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    context.zosLabel(error!),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (row != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${row['origin']}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Icon(Icons.arrow_forward, size: 20),
                            Text(
                              '${row['destination']}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                        Text(when(row['departure_at'])),
                        const SizedBox(height: 12),
                        for (final (i, name)
                            in (row['passengers'] as List).indexed)
                          Text(
                            '${context.zos('ticketSeat')} ${row['seats'][i]} · $name',
                          ),
                        const SizedBox(height: 12),
                        Text('${row['total_iqd']} IQD'),
                        Text(
                          context.zos(
                            row['wallet_paid'] == true
                                ? 'ticketWalletPaid'
                                : row['cash_received'] == true
                                ? 'ticketCashRecorded'
                                : 'ticketCashDue',
                          ),
                        ),
                        if (row['status'] == 'checked_in') ...[
                          const Icon(
                            Icons.check_circle,
                            color: Colors.green,
                            size: 40,
                          ),
                          Text(context.zos('ticketBoarded')),
                        ] else if (row['can_board'] != true)
                          Text(context.zos('ticketUnavailable'))
                        else ...[
                          if (cashDue)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: cash,
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => cash = v == true),
                              title: Text(context.zos('ticketCashConfirm')),
                            ),
                          FilledButton(
                            onPressed: busy || cashDue && !cash ? null : board,
                            child: Text(context.zos('confirmBoarding')),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                context.zos('assignedDepartures'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (departures.isEmpty) Text(context.zos('noAssignedDepartures')),
              for (final d in departures)
                ListTile(
                  leading: const Icon(Icons.directions_bus),
                  title: Text('${d['origin']} / ${d['destination']}'),
                  subtitle: Text(when(d['departure_at'])),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TicketScanner extends StatefulWidget {
  const _TicketScanner();
  @override
  State<_TicketScanner> createState() => _TicketScannerState();
}

class _TicketScannerState extends State<_TicketScanner>
    with WidgetsBindingObserver {
  final controller = MobileScannerController(
    autoStart: false,
    formats: [BarcodeFormat.qrCode],
  );
  bool visible = false, resumed = true, handled = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> syncCamera() async {
    if (!mounted) return;
    try {
      if (visible && resumed && !handled) {
        await controller.start();
      } else {
        await controller.stop();
      }
    } catch (_) {
      /* Scanner displays its camera error and manual entry remains available. */
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    WidgetsBinding.instance.addPostFrameCallback((_) => syncCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    resumed = state == AppLifecycleState.resumed;
    unawaited(syncCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.zos('scanBusTicket'))),
    body: MobileScanner(
      controller: controller,
      onDetect: (capture) {
        final value = capture.barcodes.firstOrNull?.rawValue?.trim();
        if (!handled &&
            visible &&
            resumed &&
            value != null &&
            value.startsWith('kss://reservation/') &&
            value.length <= 160) {
          handled = true;
          unawaited(controller.stop());
          Navigator.of(context).pop(value);
        }
      },
    ),
    bottomNavigationBar: SafeArea(
      child: TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.zos('enterTicketManually')),
      ),
    ),
  );
}
