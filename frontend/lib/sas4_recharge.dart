import 'app_language.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'payment_amount.dart';
import 'section_access.dart';
import 'payment_settings.dart';
import 'client_plan_card.dart';
import 'fib_payment_panel.dart';
import 'package:url_launcher/link.dart';
import 'kss_qr_view.dart';

class Sas4Recharge extends StatefulWidget {
  final Api api;
  final int userId;
  final bool hasUnsavedEdits;
  final String? initialMethod;
  final DateTime Function()? currentTime;
  const Sas4Recharge({
    super.key,
    required this.api,
    required this.userId,
    this.hasUnsavedEdits = false,
    this.initialMethod,
    this.currentTime,
  });
  @override
  State<Sas4Recharge> createState() => _Sas4RechargeState();
}

class _Sas4RechargeState extends State<Sas4Recharge> with LanguageRebuild {
  final pin = TextEditingController();
  final form = GlobalKey<FormState>();
  Map<String, dynamic>? info;
  final gateways = <String, dynamic>{};
  Map<String, dynamic>? order;
  List<dynamic> history = [];
  List<dynamic> savedCards = [];
  String? selectedCard;
  String? issuedPin;
  String? cardsError;
  bool cardsLoading = false;
  bool choosingPackage = false, packagesLoading = false, recharged = false;
  bool choosingMethod = false;
  List<Map<String, dynamic>> packages = [];
  Map<String, dynamic>? selectedPackage;
  String? packagesError;
  List<Map<String, dynamic>> creditPackages = [];
  int? creditProfileId;
  String? creditPackagesError;
  bool? creditCanChange;
  bool confirming = false;
  int cardsVersion = 0;
  String method = 'credit';
  int? extensionId;
  bool loading = true;
  bool submitting = false;
  bool submitted = false;
  bool polling = false;
  bool showPin = false;
  String? error;
  String? connectionMessage;
  Timer? timer;
  Timer? countdown;
  DateTime? get paymentDeadline => order?['provider'] == 'fib'
      ? DateTime.tryParse(
          order?['expires_at'] ?? order?['checkout']?['valid_until'] ?? '',
        )
      : null;
  int? get paymentSecondsLeft {
    final deadline = paymentDeadline;
    if (deadline == null) return null;
    return (deadline
                .difference(widget.currentTime?.call() ?? DateTime.now())
                .inMilliseconds /
            1000)
        .ceil()
        .clamp(0, 300);
  }

  bool get paymentWindowEnded => paymentSecondsLeft == 0;
  Map? get selectedCardData =>
      savedCards.where((card) => card['id'] == selectedCard).firstOrNull
          as Map?;
  bool get bank => method == 'fib' || method == 'fastpay';
  Map get methods => info?['methods'] as Map? ?? {'card': true};
  bool get permitted =>
      methods[method == 'fib'
              ? 'card'
              : bank
              ? 'credit'
              : method] ==
          true &&
      (method != 'fib' ||
          canEditSection(widget.api.user ?? {}, 'fib_recharge'));
  bool get ready =>
      canEditSection(widget.api.user ?? {}, 'isp_card') &&
      error == null &&
      permitted &&
      (!bank || gateways[method]?['configured'] == true) &&
      (method != 'fib' ||
          (selectedCardData?['price_iqd'] != null &&
              !cardsLoading &&
              !choosingPackage)) &&
      (method != 'extend' ||
          (extensionId != null && info?['extension']?['cost'] != null)) &&
      (method != 'credit' ||
          (info?['manager_cost'] != null && info?['profile_id'] is int)) &&
      (method != 'fastpay' || info?['customer_price'] != null);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    countdown?.cancel();
    pin.dispose();
    super.dispose();
  }

  Future<void> load({int? selectedExtension, bool quoteOnly = false}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final suffix = selectedExtension == null
          ? ''
          : '?extension_id=$selectedExtension';
      final data = await widget.api.request(
        '/integrations/sas4/users/${widget.userId}/recharge$suffix',
      );
      if (!mounted) return;
      setState(() {
        final initial = info == null;
        info = Map<String, dynamic>.from(data);
        if (creditProfileId == null || quoteOnly) {
          creditProfileId = info?['profile_id'] as int?;
        }
        extensionId = info?['extension']?['id'];
        if (initial) {
          method =
              widget.initialMethod ??
              (methods['credit'] == true ? 'credit' : 'fib');
        }
      });
      if (selectedExtension == null &&
          !quoteOnly &&
          methods['credit'] == true) {
        try {
          final choices = await widget.api.request(
            '/integrations/sas4/users/${widget.userId}/recharge/packages',
          );
          if (!mounted) return;
          setState(() {
            creditPackages = (choices['items'] as List)
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
            creditPackagesError = null;
            creditCanChange = choices['can_change'] as bool?;
          });
        } catch (_) {
          if (!mounted) return;
          setState(() {
            creditPackages = [];
            creditCanChange = null;
            creditPackagesError =
                'Package choices are unavailable. Reopen recharge to retry.';
          });
        }
      }
      if (selectedExtension == null && !quoteOnly) {
        try {
          final configs = await widget.api.request('/payments/methods');
          final payments = await widget.api.request(
            '/payments/users/${widget.userId}',
          );
          if (!mounted) return;
          setState(() {
            if (configs is List) {
              for (final row in configs) {
                gateways[row['provider']] = row;
              }
            }
            history = payments is List ? payments : [];
            final pending = history
                .where(
                  (o) => [
                    'creating',
                    'pending',
                    'activating',
                    'paid_review',
                    'creation_unknown',
                    'review_required',
                  ].contains(o['status']),
                )
                .firstOrNull;
            if (pending != null) {
              order = Map<String, dynamic>.from(pending);
              submitted = true;
            }
          });
          if (order != null) startPolling();
          if (methods['card'] == true &&
              hasSection(widget.api.user ?? {}, 'fib_recharge')) {
            await loadCards();
          }
        } catch (_) {
          /* Direct AirLink recharge remains available if payment setup cannot load. */
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void startPolling() {
    timer?.cancel();
    countdown?.cancel();
    if (order != null &&
        ['pending', 'creating', 'activating'].contains(order!['status'])) {
      timer = Timer.periodic(const Duration(seconds: 5), (_) => checkPayment());
    }
    if (order?['status'] == 'pending' &&
        paymentDeadline != null &&
        !paymentWindowEnded) {
      countdown = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || order?['status'] != 'pending') {
          countdown?.cancel();
          return;
        }
        setState(() {});
        if (paymentWindowEnded) {
          countdown?.cancel();
          checkPayment();
        }
      });
    }
  }

  Future<void> loadCards() async {
    final version = ++cardsVersion;
    final profile = selectedPackage?['profile_id'] ?? info!['profile_id'];
    setState(() {
      cardsLoading = true;
      cardsError = null;
      selectedCard = null;
    });
    try {
      final data = await widget.api.request(
        '/payments/users/${widget.userId}/radius-card${selectedPackage == null ? '' : '?package_profile_id=$profile'}',
      );
      if (!mounted || version != cardsVersion) return;
      setState(() {
        savedCards = (data['items'] as List)
            .where(
              (card) =>
                  card['profile_id'] == profile && card['price_iqd'] != null,
            )
            .toList();
        selectedCard = savedCards.isEmpty
            ? null
            : savedCards.first['id'] as String;
      });
    } catch (e) {
      if (mounted && version == cardsVersion) {
        setState(() {
          savedCards = [];
          cardsError = e.toString();
        });
      }
    } finally {
      if (mounted && version == cardsVersion) {
        setState(() => cardsLoading = false);
      }
    }
  }

  Future<void> loadPackages() async {
    if (submitting || order != null || !permitted) return;
    setState(() {
      choosingPackage = true;
      packagesLoading = true;
      packagesError = null;
    });
    try {
      final data = await widget.api.request(
        '/payments/users/${widget.userId}/packages',
      );
      if (mounted) {
        setState(
          () => packages = (data['items'] as List)
              .map((p) => Map<String, dynamic>.from(p))
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) setState(() => packagesError = e.toString());
    } finally {
      if (mounted) setState(() => packagesLoading = false);
    }
  }

  Future<void> choosePackage(Map<String, dynamic> plan) async {
    if (submitting || loading || cardsLoading || order != null) return;
    setState(() {
      selectedPackage = plan;
      choosingPackage = false;
      selectedCard = null;
      method = 'fib';
      error = null;
    });
    await load();
  }

  Widget packageChoices() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${tr('Selected package')}: ${selectedPackage?['name'] ?? info?['profile'] ?? '—'}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: packagesLoading || loading
            ? null
            : () {
                if (choosingPackage) {
                  setState(() => choosingPackage = false);
                } else {
                  loadPackages();
                }
              },
        icon: const Icon(Icons.credit_card),
        label: AppText(choosingPackage ? 'Back to checkout' : 'Choose package'),
      ),
      if (choosingPackage) ...[
        if (packagesLoading) const LinearProgressIndicator(),
        if (packagesError != null) Text(packagesError!),
        if (!packagesLoading && packagesError == null && packages.isEmpty)
          const AppText(
            'No AirLink plans are available. Please refresh or contact your provider.',
          ),
        for (final plan in packages)
          ClientPlanCard(
            plan: plan,
            current: plan['profile_id'] == info?['profile_id'],
            onRecharge: loading || cardsLoading || packagesLoading || !permitted
                ? null
                : () => choosePackage(plan),
          ),
      ],
      const SizedBox(height: 12),
    ],
  );

  Future<void> getIssuedPin() async {
    if (submitting) return;
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final data = await widget.api.request(
        '/payments/orders/${order!['id']}/pin',
        method: 'POST',
      );
      if (mounted) setState(() => issuedPin = data['pin'] as String);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> checkPayment() async {
    if (polling || order == null) return;
    final id = order!['id'];
    polling = true;
    try {
      final expired =
          order!['provider'] == 'fib' &&
          order!['status'] == 'pending' &&
          paymentWindowEnded;
      final response = await widget.api.request(
        '/payments/orders/$id${expired ? '/retry' : ''}',
        method: expired ? 'POST' : 'GET',
        retry: false,
      );
      final data = expired ? response['payment'] : response;
      if (!mounted || order?['id'] != id) return;
      setState(() {
        order = Map<String, dynamic>.from(data);
        error = null;
      });
      if (order!['status'] == 'completed') {
        timer?.cancel();
        countdown?.cancel();
        if (order!['provider'] == 'fib') {
          setState(() => recharged = true);
        } else {
          Navigator.pop(context, true);
        }
      } else if (![
        'pending',
        'creating',
        'activating',
      ].contains(order!['status'])) {
        timer?.cancel();
        countdown?.cancel();
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      polling = false;
    }
  }

  Future<void> checkFibConnection() async {
    setState(() {
      submitting = true;
      connectionMessage = null;
    });
    try {
      final result = await widget.api.request(
        '/payments/gateways/fib/test',
        method: 'POST',
        retry: false,
      );
      if (mounted) {
        setState(
          () => connectionMessage =
              '${result['environment']}: ${result['detail']}',
        );
      }
    } catch (e) {
      if (mounted) setState(() => connectionMessage = e.toString());
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> retryCheckout() async {
    if (submitting || polling || order == null) return;
    timer?.cancel();
    countdown?.cancel();
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      if (order!['provider'] == 'fib' &&
          !['completed', 'sandbox_paid'].contains(order!['status'])) {
        final result = await widget.api.request(
          '/payments/orders/${order!['id']}/retry',
          method: 'POST',
          retry: false,
        );
        if (!mounted) return;
        setState(() => order = Map<String, dynamic>.from(result['payment']));
        if (order!['status'] == 'completed') setState(() => recharged = true);
        if (result['can_retry'] != true) return;
      }
      if (!mounted) return;
      setState(() {
        method = order!['provider'];
        if (['completed', 'sandbox_paid'].contains(order!['status'])) {
          selectedPackage = null;
        }
        order = null;
        issuedPin = null;
        connectionMessage = null;
        submitted = false;
        error = null;
      });
      await load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => submitting = false);
        startPolling();
      }
    }
  }

  Future<void> reviewCreation() async {
    bool checked = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const AppText('Review unconfirmed payment'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppText(
                  'Check this attempt in FIB before releasing the card. If a payment exists or money was received, leave this order reserved to avoid a duplicate charge.',
                ),
                SelectableText(
                  'AirLink reference: ${order!['id']}\nAmount: ${displayPaymentAmount(order!['amount'])} ${order!['currency']}',
                ),
                CheckboxListTile(
                  value: checked,
                  onChanged: (value) => update(() => checked = value == true),
                  title: const AppText(
                    'I checked FIB and confirmed no payment was created or paid.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const AppText('Cancel'),
            ),
            FilledButton(
              onPressed: checked ? () => Navigator.pop(context, true) : null,
              child: const AppText('Release reserved card'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final data = await widget.api.request(
        '/payments/orders/${order!['id']}/review-creation',
        method: 'POST',
        retry: false,
        body: {'confirmed_not_created': true},
      );
      if (mounted) setState(() => order = Map<String, dynamic>.from(data));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> recharge() async {
    if (submitting ||
        submitted ||
        confirming ||
        !ready ||
        !form.currentState!.validate()) {
      return;
    }
    if (method == 'credit') {
      setState(() => confirming = true);
      try {
        final target = creditProfileId ?? info!['profile_id'];
        if (target != info!['profile_id']) {
          final plan = creditPackages.firstWhere(
            (p) => p['profile_id'] == target,
          );
          final change = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const AppText('Change package?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${info!['username']}: ${info!['profile']} → ${plan['name']}',
                  ),
                  const SizedBox(height: 12),
                  const AppText(
                    'This changes the subscriber package immediately. You will review the new recharge cost before confirming the charge.',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const AppText('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const AppText('Change package and review price'),
                ),
              ],
            ),
          );
          if (change != true || !mounted) return;
          setState(() {
            submitting = true;
            submitted = true;
          });
          final saved = await widget.api.request(
            '/integrations/sas4/users/${widget.userId}',
            method: 'PUT',
            retry: false,
            body: {
              'changes': {'profile_id': target},
            },
          );
          if (saved['saved'] != true) {
            throw StateError(
              'Package change was not confirmed. Reopen this user before retrying.',
            );
          }
          await load(quoteOnly: true);
          if (!mounted) return;
          if (error != null ||
              info?['profile_id'] != target ||
              info?['manager_cost'] == null) {
            throw StateError(
              'The new recharge price could not be verified. Reopen this user before retrying.',
            );
          }
          setState(() {
            submitting = false;
            submitted = false;
          });
        }
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const AppText('Confirm recharge'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('User: ${info!['username']}'),
                Text('${tr('Selected package')}: ${info!['profile']}'),
                Text(
                  'Recharge cost: ${info!['manager_cost']} ${info!['currency'] ?? ''}',
                ),
                const SizedBox(height: 12),
                const AppText(
                  'Are you sure you want to recharge this subscriber using Manager balance?',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const AppText('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const AppText('Confirm recharge'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      } catch (e) {
        if (mounted) {
          setState(() {
            error = e.toString();
            submitting = false;
          });
        }
        return;
      } finally {
        if (mounted) setState(() => confirming = false);
      }
    }
    setState(() {
      submitting = true;
      submitted = true;
      error = null;
    });
    try {
      if (bank) {
        final data = await widget.api.request(
          '/payments/users/${widget.userId}',
          method: 'POST',
          retry: false,
          body: {
            'provider': method,
            'transaction_id': info!['transaction_id'],
            'expected_amount': method == 'fib'
                ? selectedCardData!['price_iqd']
                : info!['customer_price'],
            if (method != 'fib') 'expected_cost': info!['manager_cost'],
            'expected_profile_id': info!['profile_id'],
            'expected_expiration': info!['expiration'],
            if (method == 'fib') ...{
              if (selectedPackage != null)
                'package_profile_id': selectedPackage!['profile_id'],
              'card_source': selectedCardData!['card_source'] ?? 'radius_pin',
              if (selectedCardData!['card_source'] == 'saved_pin')
                'card_id': selectedCard!
              else ...{
                'radius_card_id': int.parse(selectedCard!),
                'radius_series': selectedCardData!['series'],
              },
            },
          },
        );
        if (!mounted) return;
        setState(() => order = Map<String, dynamic>.from(data));
        startPolling();
      } else {
        final data = <String, dynamic>{
          'method': method,
          'transaction_id': info!['transaction_id'],
        };
        if (method == 'card') {
          data['pin'] = pin.text.trim();
        } else {
          data.addAll({
            'expected_cost': method == 'extend'
                ? info!['extension']['cost']
                : info!['manager_cost'],
            'expected_profile_id': info!['profile_id'],
            'expected_expiration': info!['expiration'],
          });
          if (method == 'extend') data['extension_id'] = extensionId;
        }
        final result = await widget.api.request(
          '/integrations/sas4/users/${widget.userId}/recharge',
          method: 'POST',
          retry: false,
          body: data,
        );
        if (result['recharged'] != true) {
          throw Exception(
            'Recharge was not confirmed. Check this user before trying again.',
          );
        }
        pin.clear();
        if (mounted) {
          setState(() => submitting = false);
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      pin.clear();
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Widget paymentQr(String data) {
    const fallback = AppText('QR image unavailable. Use Pay with FIB.');
    Uint8List bytes;
    try {
      bytes = base64Decode(data.split(',').last);
    } on FormatException {
      return fallback;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: KssQrBox(
        child: Container(
          key: const ValueKey('bank-payment-qr'),
          padding: const EdgeInsets.all(16),
          color: Colors.white,
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.none,
            semanticLabel: tr('Scan this QR code with FIB Bank to pay'),
            errorBuilder: (_, _, _) => fallback,
          ),
        ),
      ),
    );
  }

  void backFromRecharge() {
    if (submitting) return;
    if (order == null && choosingPackage) {
      setState(() => choosingPackage = false);
    } else if (order == null && method == 'fib' && !choosingMethod) {
      setState(() => choosingMethod = true);
    } else {
      Navigator.pop(context, recharged);
    }
  }

  bool get compactFibCheckout =>
      order == null && method == 'fib' && !choosingMethod;

  Widget fibCheckout() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      packageChoices(),
      Text(
        'Customer payment: ${displayPaymentAmount(selectedCardData?['price_iqd'] ?? 'Unavailable')} IQD',
        key: const ValueKey('customer-payment-price'),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      if (cardsLoading) const LinearProgressIndicator(),
      if (cardsError != null) Text(cardsError!),
      if (!cardsLoading && cardsError == null && selectedCardData == null)
        const AppText(
          'No unused card is available for this package. Choose another package or contact your provider.',
        ),
      if (!permitted) const AppText('FIB recharge permission is required.'),
      if (gateways['fib']?['configured'] != true)
        AppText(
          gateways['fib']?['allowed'] == false
              ? 'This payment account is not assigned to you. Ask the owner for access.'
              : widget.api.user?['role'] == 'owner'
              ? 'Configure this bank and manager access in Payment setup.'
              : 'This bank is not available yet. Ask the owner to complete Payment setup. You do not need bank credentials.',
        ),
    ],
  );

  bool get compactFibPayment =>
      order?['provider'] == 'fib' &&
      order?['status'] == 'pending' &&
      !paymentWindowEnded;

  Widget paymentView() {
    final checkout = order!['checkout'] as Map? ?? {};
    final status = order!['status'];
    if (compactFibPayment) {
      return FibPaymentPanel(
        username: info?['username']?.toString() ?? widget.userId.toString(),
        amount:
            '${displayPaymentAmount(order!['amount'])} ${order!['currency']}',
        secondsLeft: paymentSecondsLeft,
        link: checkout['app_links']?['personal'] as String?,
        qr: checkout['qr_data'] is String
            ? paymentQr(checkout['qr_data'])
            : checkout['qr_url'] is String
            ? KssQrBox(
                child: Image.network(
                  checkout['qr_url'],
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const AppText('QR image unavailable. Use Pay with FIB.'),
                ),
              )
            : const SizedBox.shrink(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          order!['provider'] == 'fib' ? 'FIB Bank' : 'FastPay',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          '${displayPaymentAmount(order!['amount'])} ${order!['currency']}',
          key: const ValueKey('bank-payment-amount'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (order!['profile'] != null) Text('Profile: ${order!['profile']}'),
        if (order!['card_label'] != null)
          Text('Recharge card: ${order!['card_label']}'),
        if (order!['environment'] == 'sandbox')
          const AppText(
            'Sandbox payment: no real PIN is issued or service recharged.',
          ),
        const SizedBox(height: 12),
        if (status == 'pending' && !paymentWindowEnded) ...[
          if (paymentSecondsLeft != null)
            Text(
              'Time left to pay: ${(paymentSecondsLeft! ~/ 60).toString().padLeft(2, '0')}:${(paymentSecondsLeft! % 60).toString().padLeft(2, '0')}',
              key: const ValueKey('fib-payment-countdown'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          if (order!['provider'] == 'fib') ...[
            const AppText('Scan this QR code with FIB Bank to pay'),
            const SizedBox(height: 8),
          ],
          AppText(
            order!['auto_recharge'] == true
                ? 'After FIB verifies payment, your reserved card will automatically recharge this customer.'
                : order!['fulfillment'] == 'saved_pin'
                ? 'After payment is verified, your reserved recharge PIN will be available here.'
                : 'Scan with the banking app to pay. Payment is verified automatically before service is recharged.',
          ),
          const SizedBox(height: 12),
          if (checkout['app_links'] is Map) ...[
            if (checkout['app_links']['personal'] is String)
              Link(
                uri: Uri.parse(checkout['app_links']['personal']),
                target: LinkTarget.self,
                builder: (context, followLink) => FilledButton.icon(
                  key: const ValueKey('fib-pay-personal'),
                  onPressed: followLink,
                  icon: const Icon(Icons.payment),
                  label: const AppText('Pay with FIB'),
                ),
              ),
            if (checkout['app_links']['personal'] is String)
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: checkout['app_links']['personal']),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: AppText(
                          'Payment link copied. Share it with the customer.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const AppText('Copy customer payment link'),
              ),
          ],
          if (order!['provider'] == 'fib')
            const AppText(
              'On Android or iPhone, tap Pay with FIB to open the payment in the FIB app. On another device, scan the QR code.',
            ),
          if (checkout['qr_data'] is String) paymentQr(checkout['qr_data']),
          if (checkout['qr_url'] is String)
            KssQrBox(
              child: Image.network(
                checkout['qr_url'],
                fit: BoxFit.contain,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, _, _) => const AppText(
                  'QR image unavailable. Check merchant setup before retrying.',
                ),
              ),
            ),
          if (checkout['code'] != null)
            SelectableText('Payment code: ${checkout['code']}'),
        ],
        const SizedBox(height: 12),
        Text(switch (status) {
          'creating' => 'Creating payment…',
          'pending' =>
            paymentWindowEnded
                ? 'Payment window expired. Waiting for FIB confirmation. The recharge PIN remains locked.'
                : 'Waiting for payment…',
          'activating' => 'Payment verified. Recharging service…',
          'completed' => 'Payment verified and service recharged.',
          'pin_ready' => 'Payment verified. Your recharge PIN is ready.',
          'sandbox_paid' =>
            'Test payment verified. No real service was recharged.',
          'declined' => 'Payment declined or expired.',
          'expired' => 'Payment expired. No recharge PIN was issued or used.',
          _ =>
            order!['detail'] ??
                'Check the merchant portal before starting another payment.',
        }),
        if (order!['provider'] == 'fib' &&
            !canEditSection(widget.api.user ?? {}, 'payment_gateways') &&
            ['creation_failed', 'creation_unknown'].contains(status))
          const AppText(
            'Ask the owner to check the bank connection or review this payment using the reference below.',
          ),
        if (order!['provider'] == 'fib' &&
            canEditSection(widget.api.user ?? {}, 'payment_gateways') &&
            ['creation_failed', 'creation_unknown'].contains(status)) ...[
          if (connectionMessage != null) Text(connectionMessage!),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: submitting ? null : checkFibConnection,
                child: const AppText('Check FIB connection'),
              ),
              TextButton(
                onPressed: submitting
                    ? null
                    : () => showDialog(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const AppText('Payment setup'),
                          content: SizedBox(
                            width: 520,
                            child: SingleChildScrollView(
                              child: PaymentSettings(
                                api: widget.api,
                                embedded: true,
                              ),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const AppText('Close'),
                            ),
                          ],
                        ),
                      ),
                child: const AppText('Payment setup'),
              ),
            ],
          ),
          if (order!['can_review_creation'] == true)
            OutlinedButton(
              onPressed: submitting ? null : reviewCreation,
              child: const AppText('Review unconfirmed payment'),
            ),
        ],
        if ([
              'creation_failed',
              'expired',
              'declined',
              'completed',
              'sandbox_paid',
            ].contains(status) ||
            (order!['provider'] == 'fib' &&
                status == 'pending' &&
                paymentWindowEnded))
          FilledButton(
            onPressed: submitting ? null : retryCheckout,
            child: AppText(
              ['completed', 'sandbox_paid', 'declined'].contains(status) ||
                      (status == 'pending' && paymentWindowEnded)
                  ? 'Recharge again'
                  : status == 'expired'
                  ? 'Start new payment'
                  : 'Review price and retry',
            ),
          ),
        if (order!['status'] == 'pin_ready' &&
            order!['auto_recharge'] != true) ...[
          if (issuedPin == null)
            FilledButton(
              onPressed: submitting ? null : getIssuedPin,
              child: const AppText('Show recharge PIN'),
            ),
          if (issuedPin != null) ...[
            SelectableText(
              issuedPin!,
              key: const ValueKey('issued-recharge-pin'),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: issuedPin!));
                  },
                  icon: const Icon(Icons.copy),
                  label: const AppText('Copy PIN'),
                ),
                FilledButton.icon(
                  onPressed: () => setState(() {
                    pin.text = issuedPin!;
                    info = {...info!, 'transaction_id': order!['id']};
                    order = null;
                    issuedPin = null;
                    method = 'card';
                    submitted = false;
                    error = null;
                  }),
                  icon: const Icon(Icons.credit_card),
                  label: const AppText('Use PIN to recharge'),
                ),
              ],
            ),
          ],
        ],
        if (order!['detail'] != null &&
            ['pending', 'activating'].contains(status))
          Text(order!['detail']),
        const SizedBox(height: 8),
        SelectableText(
          'Reference: ${order!['id']}',
          style: const TextStyle(fontSize: 12),
        ),
        if (['pending', 'creating', 'activating'].contains(status))
          const AppText(
            'You can close this window. Payment checks continue on the server.',
            style: TextStyle(fontSize: 12),
          ),
      ],
    );
  }

  Widget rechargeMethods() {
    const types = [
      ('credit', 'Manager balance', Icons.account_balance_wallet_outlined),
      ('fib', 'FIB Bank', Icons.account_balance_outlined),
      ('fastpay', 'FastPay', Icons.payments_outlined),
    ];
    bool selected(String type) => method == type;
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final type in types)
          SizedBox(
            width: 104,
            height: 104,
            child: Semantics(
              selected: selected(type.$1),
              child: Material(
                color: selected(type.$1)
                    ? colors.primaryContainer
                    : colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: selected(type.$1)
                        ? colors.primary
                        : colors.outlineVariant,
                    width: selected(type.$1) ? 2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('recharge-method-${type.$1}'),
                  onTap: loading || submitted || submitting || confirming
                      ? null
                      : () => setState(() {
                          method = type.$1;
                          choosingMethod = false;
                          error = null;
                        }),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          type.$3,
                          size: 28,
                          color: selected(type.$1)
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: 8),
                        Flexible(
                          child: AppText(
                            type.$2,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: selected(type.$1)
                                  ? colors.onPrimaryContainer
                                  : colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget cardPinSection() => Card.outlined(
    key: const ValueKey('recharge-pin-section'),
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppText(
            'Recharge with PIN',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const AppText(
            'Enter the PIN from your recharge card, then press Recharge card.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('recharge-card-pin'),
            controller: pin,
            enabled: !loading && !submitted && permitted,
            obscureText: !showPin,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: tr('Card PIN'),
              counterText: '',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: tr(showPin ? 'Hide PIN' : 'Show PIN'),
                onPressed: submitted
                    ? null
                    : () => setState(() => showPin = !showPin),
                icon: Icon(showPin ? Icons.visibility_off : Icons.visibility),
              ),
            ),
            validator: (value) =>
                value == null ||
                    value.trim().isEmpty ||
                    value.trim().runes.any((c) => c < 32)
                ? tr('Enter the card PIN')
                : null,
            onFieldSubmitted: (_) => recharge(),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: AlertDialog(
      title: compactFibPayment || compactFibCheckout
          ? null
          : const AppText('Recharge card'),
      content: SizedBox(
        width: method == 'fib' ? 620 : 460,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (loading) const LinearProgressIndicator(),
                if (info != null) ...[
                  if (!compactFibPayment && !compactFibCheckout) ...[
                    Text(
                      'User: ${info!['username']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text('Profile: ${info!['profile'] ?? '—'}'),
                    Text('Current expiry: ${info!['expiration'] ?? '—'}'),
                    if (widget.hasUnsavedEdits) ...[
                      const SizedBox(height: 12),
                      const AppText(
                        'Your edits will stay unsaved. Recharge uses the current AirLink profile and expiry shown above.',
                      ),
                    ],
                    const SizedBox(height: 20),
                  ],
                  if (order != null)
                    paymentView()
                  else if (choosingMethod)
                    rechargeMethods()
                  else if (compactFibCheckout)
                    fibCheckout()
                  else ...[
                    rechargeMethods(),
                    const SizedBox(height: 16),
                    if (!permitted)
                      AppText(
                        method == 'fib' &&
                                !canEditSection(
                                  widget.api.user ?? {},
                                  'fib_recharge',
                                )
                            ? 'Ask the owner to enable FIB Bank recharge in your Access Role.'
                            : 'Your AirLink account does not have permission for this method.',
                      ),
                    if (bank && gateways[method]?['configured'] != true)
                      AppText(
                        gateways[method]?['allowed'] == false
                            ? 'This payment account is not assigned to you. Ask the owner for access.'
                            : widget.api.user?['role'] == 'owner'
                            ? 'Configure this bank and manager access in Payment setup.'
                            : 'This bank is not available yet. Ask the owner to complete Payment setup. You do not need bank credentials.',
                      ),
                    if (bank && gateways[method]?['configured'] == true) ...[
                      if (method == 'fib') packageChoices(),
                      Text(
                        'Customer payment: ${method == 'fib' ? displayPaymentAmount(selectedCardData?['price_iqd'] ?? 'Unavailable') : (info!['customer_price'] ?? 'Unavailable')} ${method == 'fib' ? 'IQD' : info!['currency'] ?? ''}',
                        key: const ValueKey('customer-payment-price'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      if (method != 'fib')
                        Text(
                          'AirLink manager cost: ${info!['manager_cost'] ?? 'Unavailable'} ${info!['currency'] ?? ''}',
                        ),
                      Text(
                        gateways[method]['environment'] == 'sandbox'
                            ? 'Sandbox: no real PIN is issued or service recharged.'
                            : method == 'fib'
                            ? 'AirLink holds the selected AirLink PIN for this payment. After FIB verifies payment, the PIN automatically recharges this customer.'
                            : 'Production: payment will be collected, then service recharged from your AirLink manager balance.',
                      ),
                      if (method == 'fib') ...[
                        const SizedBox(height: 8),
                        const AppText(
                          'An unused shared card is selected for the chosen package. FIB charges the card value shown here.',
                        ),
                        if (cardsLoading) const LinearProgressIndicator(),
                        if (cardsError != null) Text(cardsError!),
                        if (selectedCardData != null)
                          Text(
                            'Selected card: ${selectedCardData!['label']}',
                            key: const ValueKey('fib-selected-card'),
                          ),
                        if (!cardsLoading && savedCards.isEmpty)
                          const AppText(
                            'No unused AirLink Radius card matches this profile. Add unused cards in AirLink Radius, then refresh.',
                          ),
                        TextButton(
                          onPressed: cardsLoading ? null : loadCards,
                          child: const AppText('Refresh cards'),
                        ),
                        const AppText(
                          'Continue to show the customer their FIB Pay button, payment link, and QR code.',
                        ),
                      ],
                    ],
                    if (method == 'credit') ...[
                      DropdownButtonFormField<int>(
                        key: ValueKey('credit-package-$creditProfileId'),
                        initialValue: creditProfileId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: tr('Choose package'),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final plan in {
                            for (final plan in creditPackages)
                              plan['profile_id']: plan,
                            if (info!['profile_id'] is int)
                              info!['profile_id']: {
                                'profile_id': info!['profile_id'],
                                'name': info!['profile'],
                              },
                          }.values)
                            DropdownMenuItem<int>(
                              value: plan['profile_id'] as int,
                              child: Text('${plan['name']}'),
                            ),
                        ],
                        onChanged:
                            loading ||
                                submitting ||
                                submitted ||
                                confirming ||
                                !permitted
                            ? null
                            : (value) =>
                                  setState(() => creditProfileId = value),
                      ),
                      if (creditPackagesError != null)
                        Text(creditPackagesError!),
                      if (creditCanChange == false)
                        const AppText(
                          'Your SAS4 account can only recharge the current package for this subscriber.',
                        ),
                      const SizedBox(height: 12),
                      Text(
                        'Manager balance: ${info!['manager_balance'] ?? '—'}',
                      ),
                      Text(
                        creditProfileId != info!['profile_id']
                            ? tr(
                                'The recharge price will be checked after the package change.',
                              )
                            : 'Recharge cost: ${info!['manager_cost'] ?? 'Unavailable'} ${info!['currency'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const AppText(
                        'One activation will be charged to your AirLink manager balance.',
                      ),
                    ],
                    if (method == 'extend') ...[
                      DropdownButtonFormField<int>(
                        key: ValueKey(extensionId),
                        initialValue: extensionId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: tr('Select extension'),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final item
                              in (info!['extensions'] as List? ?? []))
                            DropdownMenuItem(
                              value: item['id'] as int,
                              child: Text('${item['name']}'),
                            ),
                        ],
                        onChanged: loading || submitted
                            ? null
                            : (value) {
                                if (value != null) {
                                  load(selectedExtension: value);
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                      if (extensionId == null)
                        const AppText(
                          'Test is not available for this profile. Select an allowed extension.',
                        ),
                      Text(
                        'Extension cost: ${info?['extension']?['cost'] ?? 'Unavailable'} ${info!['currency'] ?? ''}',
                      ),
                      const AppText(
                        'Extension is charged to your AirLink manager balance.',
                      ),
                      if (info!['warning'] != null) Text(info!['warning']),
                    ],
                    if (method == 'card') cardPinSection(),
                  ],
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('recharge-back'),
          onPressed: submitting ? null : backFromRecharge,
          icon: const Icon(Icons.arrow_back),
          label: const AppText('Back'),
        ),
        if (!compactFibPayment) ...[
          TextButton(
            onPressed: submitting
                ? null
                : () => Navigator.pop(context, recharged),
            child: const AppText('Close'),
          ),
          if (order == null && !choosingMethod)
            FilledButton.icon(
              onPressed:
                  loading || submitted || confirming || info == null || !ready
                  ? null
                  : recharge,
              icon: Icon(bank ? Icons.qr_code : Icons.credit_card),
              label: Text(
                submitting
                    ? 'Submitting…'
                    : method == 'fib'
                    ? 'Continue to FIB payment'
                    : method == 'fastpay'
                    ? 'Create payment'
                    : method == 'extend'
                    ? 'Extend service'
                    : 'Recharge card',
              ),
            ),
        ],
      ],
    ),
  );
}
