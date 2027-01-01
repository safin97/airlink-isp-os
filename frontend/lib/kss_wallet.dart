import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'kss_wallet_withdrawals.dart';
import 'kss_qr_view.dart';

class KssWalletPage extends StatefulWidget {
  const KssWalletPage({
    super.key,
    required this.session,
    required this.onScan,
    this.active = true,
  });
  final KssSession session;
  final VoidCallback onScan;
  final bool active;
  @override
  State<KssWalletPage> createState() => _KssWalletPageState();
}

class _KssWalletPageState extends State<KssWalletPage> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = false, busy = false;
  Timer? fundingRefresh;
  KssSession get session => widget.session;
  @override
  void initState() {
    super.initState();
    load();
    fundingRefresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (widget.active &&
          !busy &&
          (kssRows(
                data?['withdrawals'],
              ).any((row) => row['status'] == 'pending') ||
              kssRows(data?['funding']).any(
                (row) =>
                    row['status'] == 'pending' || row['status'] == 'creating',
              ))) {
        load();
      }
    });
  }

  @override
  void dispose() {
    fundingRefresh?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(KssWalletPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      session.client.token = session.client.store.read(
        session.client.storageKey,
      );
      final value = session.client.signedIn
          ? await session.client.call('/zos/kss/wallet')
          : {'config': await session.client.call('/zos/kss/wallet/config')};
      if (mounted) setState(() => data = kssMap(value));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    if (!await session.signIn(context)) return;
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await action();
      await load();
    } catch (e) {
      if (mounted) kssError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addMoney() async {
    final amount = await _amount(context, 'Add money');
    if (amount == null || !mounted) return;
    if (!await kssConfirm(
      context,
      'Add money',
      '${tr('Continue to FIB to add')} ${kssAmount(amount)}?',
    )) {
      return;
    }
    final key = kssRequestKey();
    final row = kssMap(
      await session.client.call(
        '/zos/kss/wallet/funding',
        method: 'POST',
        body: {'amount_iqd': amount, 'idempotency_key': key},
      ),
    );
    if (mounted) await showFunding(row);
  }

  Future<void> withdraw() async {
    final amount = await _amount(context, 'Withdraw cash');
    if (amount == null || !mounted) return;
    if (amount > (data?['balance_iqd'] as num? ?? 0)) {
      kssError(context, tr('Insufficient wallet balance for this withdrawal.'));
      return;
    }
    final row = await _sendWithRetry(withdrawalPath, {
      'amount_iqd': amount,
      'idempotency_key': kssRequestKey(),
    });
    if (row != null && mounted) await showWithdrawal(row);
  }

  Future<void> showWithdrawal(Map<String, dynamic> row) async {
    final current = kssMap(
      await session.client.call('$withdrawalPath/${row['id']}'),
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) =>
          KssWithdrawalDialog(client: session.client, withdrawal: current),
    );
  }

  Future<void> showFunding(Map<String, dynamic> row) async {
    await showDialog<void>(
      context: context,
      builder: (context) => KssWalletFundingDialog(
        funding: row,
        onRefresh: () async => kssMap(
          await session.client.call('/zos/kss/wallet/funding/${row['id']}'),
        ),
        onVerify: () async => kssMap(
          await session.client.call(
            '/zos/kss/wallet/funding/${row['id']}/verify',
            method: 'POST',
          ),
        ),
      ),
    );
    if (mounted) await load();
  }

  Future<void> send() async {
    final phone = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Send money')),
        content: TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: tr('Recipient phone number')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, phone.text.trim()),
            child: Text(tr('Continue')),
          ),
        ],
      ),
    );
    phone.dispose();
    if (value == null) return;
    final recipient = kssMap(
      await session.client.call(
        '/zos/kss/wallet/recipient',
        method: 'POST',
        body: {'phone': value},
      ),
    );
    if (!mounted) return;
    final amount = await _amount(context, 'Send money');
    if (amount == null || !mounted) return;
    if (!await kssConfirm(
      context,
      'Confirm transfer',
      '${tr('Send')} ${kssAmount(amount)}\n${tr('To')}: ${recipient['name']}\n${recipient['phone']}',
    )) {
      return;
    }
    final body = {
      'amount_iqd': amount,
      'recipient_id': recipient['id'],
      'idempotency_key': kssRequestKey(),
    };
    // Keep the same request body for a retry after an uncertain response.
    final receipt = await _sendWithRetry('/zos/kss/wallet/transfer', body);
    if (mounted && receipt != null) await kssShowReceipt(context, receipt);
  }

  Future<Map<String, dynamic>?> _sendWithRetry(
    String path,
    Map<String, dynamic> body,
  ) async {
    while (mounted) {
      try {
        return kssMap(
          await session.client.call(path, method: 'POST', body: body),
        );
      } catch (e) {
        if (!mounted) return null;
        if (!await kssConfirm(
          context,
          'Payment not confirmed',
          '${tr(e.toString())}\n${tr('Retry safely with the same payment request?')}',
          action: 'Try again',
        )) {
          return null;
        }
      }
    }
    return null;
  }

  Future<void> payServices() async {
    final result = await session.client.call('/zos/kss/wallet/payable');
    if (!mounted) return;
    final orders = kssRows(result['orders']);
    final row = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .75,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              tr('Pay for services'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (orders.isEmpty)
              const KssEmpty(
                'No accepted orders are available for wallet payment.',
              ),
            for (final order in orders)
              ListTile(
                title: Text('${order['app_id']}'),
                subtitle: Text('${order['id']}'),
                trailing: Text(kssAmount(order['amount_iqd'])),
                onTap: () => Navigator.pop(context, order),
              ),
          ],
        ),
      ),
    );
    if (row == null || !mounted) return;
    if (!await kssConfirm(
      context,
      'Confirm payment',
      '${row['app_id']}\n${kssAmount(row['amount_iqd'])}',
    )) {
      return;
    }
    final receipt = await _sendWithRetry('/zos/kss/wallet/pay', {
      'order_id': row['id'],
      'idempotency_key': kssRequestKey(),
    });
    if (mounted && receipt != null) await kssShowReceipt(context, receipt);
  }

  Future<void> requestMoney() async {
    final amount = await _amount(context, 'Request money');
    if (amount == null) return;
    final row = await session.client.call(
      '/zos/kss/wallet/requests',
      method: 'POST',
      body: {'amount_iqd': amount},
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => KssReceiveQrDialog(
        code: '${row['code']}',
        amount: amount,
        expiresAt: DateTime.tryParse('${row['expires_at']}') ?? DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = kssMap(data?['config']), enabled = cfg['enabled'] == true;
    final hidden = session.preferences['hide_balance'] == true;
    return KssPageBody(
      title: 'KSS Wallet',
      actions: [
        IconButton(
          onPressed: loading ? null : load,
          tooltip: tr('Refresh'),
          icon: const Icon(Icons.refresh),
        ),
      ],
      children: [
        if (error != null) KssEmpty(error!, retry: load),
        if (loading) const LinearProgressIndicator(),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [kssNavy, Color(0xff0641a8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(25),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Total balance'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(hidden ? 'Show balance' : 'Hide balance'),
                    onPressed: () => run(
                      () =>
                          session.updatePreferences({'hide_balance': !hidden}),
                    ),
                    color: Colors.white,
                    icon: Icon(
                      hidden
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                  const KssIllustration(10, size: 55),
                ],
              ),
              Text(
                hidden
                    ? '•••••• IQD'
                    : data?['balance_iqd'] == null
                    ? '— IQD'
                    : kssAmount(data!['balance_iqd']),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Your digital wallet for KSS services'),
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (!session.client.signedIn)
          FilledButton.icon(
            onPressed: () => run(() async {}),
            icon: const Icon(Icons.login),
            label: Text(tr('Sign in')),
          ),
        if (!enabled && data != null)
          const KssEmpty(
            'KSS Wallet is not enabled yet.',
            icon: Icons.account_balance_wallet_outlined,
          ),
        if (enabled)
          LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth < 380 ? 2 : 4;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.25,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                children: [
                  _action(
                    'Add money',
                    Icons.add_rounded,
                    () => run(addMoney),
                    available:
                        cfg['deposits'] == true &&
                        cfg['provider_ready'] == true,
                  ),
                  _action(
                    'Send money',
                    Icons.send_rounded,
                    () => run(send),
                    available: cfg['transfers'] == true,
                  ),
                  _action(
                    'Pay services',
                    Icons.storefront_outlined,
                    () => run(payServices),
                  ),
                  _action('QR Pay', Icons.qr_code_scanner, widget.onScan),
                  if (cfg['withdrawals'] == true)
                    _action(
                      'Withdraw cash',
                      Icons.money_outlined,
                      () => run(withdraw),
                    ),
                ],
              );
            },
          ),
        if (enabled && cfg['transfers'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => run(requestMoney),
              icon: const Icon(Icons.qr_code),
              label: Text(tr('Receive with KSS')),
            ),
          ),
        if (kssRows(data?['withdrawals']).isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            tr('Cash withdrawals'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final row in kssRows(data?['withdrawals']))
            ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: Text(kssAmount(row['amount_iqd'])),
              subtitle: Text(tr('${row['status']}')),
              onTap: busy ? null : () => run(() => showWithdrawal(row)),
            ),
        ],
        const SizedBox(height: 24),
        Text(
          tr('Transaction history'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (kssRows(data?['transactions']).isEmpty)
          const KssEmpty('No transactions yet.'),
        for (final row in kssRows(data?['transactions']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KssCard(
              padding: EdgeInsets.zero,
              onTap: () => kssShowReceipt(context, row),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: (row['delta_iqd'] as num? ?? 0) > 0
                      ? Colors.green.shade50
                      : Colors.blue.shade50,
                  child: Icon(
                    (row['delta_iqd'] as num? ?? 0) > 0
                        ? Icons.south_west
                        : Icons.north_east,
                    color: kssBlue,
                  ),
                ),
                title: Text(tr('${row['kind']}')),
                subtitle: Text(
                  '${row['created_at']}'.split('.').first.replaceAll('T', ' '),
                ),
                trailing: Text(
                  '${(row['delta_iqd'] as num? ?? 0) > 0 ? '+' : '−'}${kssAmount(row['amount_iqd'])}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        if (kssRows(data?['funding']).isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            tr('FIB payments'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final row in kssRows(data?['funding']))
            ListTile(
              title: Text(kssAmount(row['amount_iqd'])),
              subtitle: Text(tr('${row['status']}')),
              onTap: () => showFunding(row),
              trailing:
                  row['status'] == 'pending' || row['status'] == 'creating'
                  ? TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              final value = await session.client.call(
                                '/zos/kss/wallet/funding/${row['id']}/verify',
                                method: 'POST',
                              );
                              if (context.mounted) {
                                kssError(context, tr('${value['status']}'));
                              }
                            }),
                      child: Text(tr('Check payment')),
                    )
                  : null,
            ),
        ],
        const SizedBox(height: 18),
        KssCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.account_balance, color: kssBlue),
            title: Text(tr('Payment methods')),
            subtitle: Text(
              cfg['provider_ready'] == true
                  ? tr('FIB bank payments')
                  : tr('FIB merchant setup is required before adding money.'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _action(
    String title,
    IconData icon,
    VoidCallback action, {
    bool available = true,
  }) => KssCard(
    padding: const EdgeInsets.all(8),
    onTap: busy || !available ? null : action,
    child: Opacity(
      opacity: available ? 1 : .4,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: kssBlue, size: 29),
          const SizedBox(height: 8),
          Text(
            tr(title),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

Future<int?> _amount(BuildContext context, String title) async {
  var amount = '';
  final value = await showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr(title)),
      content: TextField(
        onChanged: (value) => amount = value,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: tr('Amount in IQD'),
          helperText: tr('Minimum 1,000 IQD'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            final n = int.tryParse(amount);
            if (n != null && n >= 1000 && n <= 5000000) {
              Navigator.pop(context, n);
            }
          },
          child: Text(tr('Continue')),
        ),
      ],
    ),
  );
  return value;
}

class KssWalletFundingDialog extends StatefulWidget {
  const KssWalletFundingDialog({
    super.key,
    required this.funding,
    required this.onRefresh,
    required this.onVerify,
    this.now = DateTime.now,
  });
  final Map<String, dynamic> funding;
  final Future<Map<String, dynamic>> Function() onRefresh, onVerify;
  final DateTime Function() now;

  @override
  State<KssWalletFundingDialog> createState() => _KssWalletFundingDialogState();
}

class _KssWalletFundingDialogState extends State<KssWalletFundingDialog>
    with WidgetsBindingObserver {
  late Map<String, dynamic> row;
  DateTime? deadline;
  Timer? timer;
  bool checking = false, deadlineChecked = false, expanded = false;
  String? error;

  bool get pending => row['status'] == 'pending' || row['status'] == 'creating';
  int get secondsLeft => deadline == null
      ? 0
      : (deadline!.difference(widget.now()).inMilliseconds / 1000).ceil().clamp(
          0,
          180,
        );

  DateTime? timestamp(dynamic value) {
    if (value is! String) return null;
    var text = value;
    if (!RegExp(
      r'(Z|[+-]\d{2}:?\d{2})$',
      caseSensitive: false,
    ).hasMatch(text)) {
      text += 'Z';
    }
    return DateTime.tryParse(text);
  }

  void accept(Map<String, dynamic> value) {
    row = value;
    final expires =
        timestamp(row['expires_at']) ??
        timestamp(row['created_at'])?.add(const Duration(minutes: 3));
    // Use the server's clock so a phone with the wrong time gets the same limit.
    final server = timestamp(row['server_time']) ?? widget.now();
    deadline = expires == null
        ? null
        : widget.now().add(expires.difference(server));
    if (!pending) timer?.cancel();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    accept(widget.funding);
    if (pending) {
      timer = Timer.periodic(const Duration(seconds: 1), (tick) {
        if (!mounted) return;
        setState(() {});
        if (secondsLeft == 0 && !deadlineChecked) {
          check(verify: true);
        } else if (tick.tick % 10 == 0) {
          check();
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) check(verify: secondsLeft == 0);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && pending) {
      check(verify: secondsLeft == 0 && !deadlineChecked);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> check({bool verify = false}) async {
    if (checking || !pending || !mounted) return;
    if (verify && secondsLeft == 0) deadlineChecked = true;
    setState(() => checking = true);
    try {
      final result = await (verify ? widget.onVerify() : widget.onRefresh());
      if (!mounted) return;
      setState(() {
        accept(result);
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = tr('Could not check payment. Retrying automatically.'),
        );
      }
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final checkout = kssMap(row['checkout']);
    final personalLink = kssMap(checkout['app_links'])['personal'];
    final payable = row['status'] == 'pending' && secondsLeft > 0;
    final left = secondsLeft;
    if (expanded) {
      return KssQrFullscreen(
        share: kssQrFullscreenShare,
        title: 'FIB payment',
        amount: kssAmount(row['amount_iqd']),
        qr: payable && checkout['qr_data'] is String
            ? _ProviderQr(
                '${checkout['qr_data']}',
                key: const ValueKey('wallet-funding-qr'),
              )
            : Center(
                child: Text(
                  tr(
                    row['status'] == 'cancelled'
                        ? 'Cancelled'
                        : '${row['status']}',
                  ),
                ),
              ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pending)
              Text(
                '${tr('Time left to pay')}: ${(left ~/ 60).toString().padLeft(2, '0')}:${(left % 60).toString().padLeft(2, '0')}',
                key: const ValueKey('wallet-funding-countdown'),
              ),
            if (pending && left == 0)
              Text(
                tr('Payment window ended. Confirming cancellation with FIB.'),
                textAlign: TextAlign.center,
              ),
            if (error != null)
              Text(error!, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
        onClose: () => setState(() => expanded = false),
      );
    }
    return AlertDialog(
      title: Text(tr('FIB payment')),
      insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
      contentPadding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                kssAmount(row['amount_iqd']),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  row['status'] == 'cancelled'
                      ? 'Cancelled'
                      : '${row['status']}',
                ),
                key: const ValueKey('wallet-funding-status'),
              ),
              if (pending) ...[
                const SizedBox(height: 12),
                Text(
                  '${tr('Time left to pay')}: ${(left ~/ 60).toString().padLeft(2, '0')}:${(left % 60).toString().padLeft(2, '0')}',
                  key: const ValueKey('wallet-funding-countdown'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    left == 0
                        ? 'Payment window ended. Confirming cancellation with FIB.'
                        : 'Unpaid top-ups are canceled after 3 minutes.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (payable) ...[
                if (checkout['qr_data'] is String) ...[
                  Padding(
                    key: const ValueKey('wallet-funding-qr'),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: GestureDetector(
                      onTap: () => setState(() => expanded = true),
                      child: KssQrBox(
                        child: _ProviderQr('${checkout['qr_data']}'),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('wallet-funding-enlarge'),
                    onPressed: () => setState(() => expanded = true),
                    icon: const Icon(Icons.fullscreen),
                    label: Text(tr('Full screen')),
                  ),
                ],
                if (checkout['code'] != null)
                  SelectableText('${checkout['code']}'),
                if (personalLink is String)
                  IconButton(
                    key: const ValueKey('wallet-open-fib-personal'),
                    tooltip: tr('FIB Personal'),
                    iconSize: 64,
                    padding: const EdgeInsets.all(8),
                    onPressed: () => launchUrl(
                      Uri.parse(personalLink),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.asset(
                        'assets/branding/fib-personal-app.jpg',
                        width: 64,
                        height: 64,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
              ],
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, textAlign: TextAlign.center),
              ],
              if (pending && left > 0) ...[
                const SizedBox(height: 12),
                Text(
                  tr(
                    'Your balance updates only after the bank confirms payment.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
        if (pending)
          FilledButton(
            onPressed: checking ? null : () => check(verify: true),
            child: Text(tr(checking ? 'Checking payment…' : 'Check payment')),
          ),
      ],
    );
  }
}

class _ProviderQr extends StatelessWidget {
  const _ProviderQr(this.data, {super.key});
  final String data;
  @override
  Widget build(BuildContext context) {
    try {
      return Image.memory(
        base64Decode(data.split(',').last),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.none,
        errorBuilder: (_, _, _) => const Icon(Icons.qr_code),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
}

Future<void> kssShowReceipt(
  BuildContext context,
  Map<String, dynamic> receipt,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(tr('Payment receipt')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 44),
          const SizedBox(height: 14),
          Text(
            kssAmount(receipt['amount_iqd']),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          SelectableText(
            '${tr('Status')}: ${tr('${receipt['status']}')}\n${tr('Reference')}: ${receipt['id']}\n${tr('Type')}: ${tr('${receipt['kind']}')}\n${tr('Date')}: ${receipt['created_at']}\n${tr('To')}: ${receipt['target']}',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Clipboard.setData(
          ClipboardData(
            text: const JsonEncoder.withIndent('  ').convert(receipt),
          ),
        ),
        child: Text(tr('Copy receipt')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Close')),
      ),
    ],
  ),
);
