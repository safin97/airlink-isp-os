import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';
import 'app_language.dart';

class FibPaymentPanel extends StatelessWidget {
  final String username, amount;
  final int? secondsLeft;
  final String? link;
  final Widget qr;

  const FibPaymentPanel({
    super.key,
    required this.username,
    required this.amount,
    required this.secondsLeft,
    required this.link,
    required this.qr,
  });

  @override
  Widget build(BuildContext context) {
    final seconds = secondsLeft?.clamp(0, 300);
    final uri = link == null ? null : Uri.tryParse(link!);
    return Column(
      key: const ValueKey('fib-payment-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${tr('User')}: $username',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        const AppText(
          'FIB Bank',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          amount,
          key: const ValueKey('bank-payment-amount'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        if (seconds != null) ...[
          Text(
            '${tr('Time left to pay')}: ${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
            key: const ValueKey('fib-payment-countdown'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
        ],
        if (uri != null && uri.scheme == 'https')
          Link(
            uri: uri,
            target: LinkTarget.self,
            builder: (_, follow) => FilledButton.icon(
              key: const ValueKey('fib-pay-personal'),
              onPressed: follow,
              icon: const Icon(Icons.payment),
              label: const AppText('Pay with FIB'),
            ),
          ),
        const SizedBox(height: 16),
        qr,
      ],
    );
  }
}
