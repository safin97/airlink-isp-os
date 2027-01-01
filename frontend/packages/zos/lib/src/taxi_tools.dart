import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'client.dart';
import 'models.dart';
import 'strings.dart';

/// Iraqi local mobile numbers need their country code for WhatsApp links.
String taxiWhatsAppNumber(String phone) {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) return digits.substring(2);
  if (RegExp(r'^07\d{9}$').hasMatch(digits)) {
    return '964${digits.substring(1)}';
  }
  return digits;
}

class TaxiTools extends StatefulWidget {
  const TaxiTools({
    super.key,
    required this.client,
    required this.order,
    this.driver = false,
  });
  final ZosClient client;
  final ZosOrder order;
  final bool driver;
  @override
  State<TaxiTools> createState() => _TaxiToolsState();
}

class _TaxiToolsState extends State<TaxiTools> {
  String? error;
  int? eta;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (widget.driver || !widget.order.onTrip) return;
    try {
      final data = await widget.client.call(
        '/zos/kss/taxi/${widget.order.id}/eta',
      );
      if (mounted) setState(() => eta = (data['minutes'] as num?)?.toInt());
    } catch (_) {}
  }

  Future<void> share() async {
    try {
      final data = await widget.client.call(
        '/zos/kss/taxi/${widget.order.id}/share',
        method: 'POST',
      );
      final origin = Uri.base.scheme.startsWith('http')
          ? Uri.base
          : Uri.parse(widget.client.base);
      final link = origin
          .replace(
            path: '/KSS/customer',
            queryParameters: {'trip': '${data['code']}'},
            fragment: '',
          )
          .toString();
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.zos('tripLinkCopied'))));
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.driver
        ? widget.order.customerPhone
        : widget.order.driverPhone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.order.driverAvatar != null)
          CircleAvatar(
            radius: 28,
            backgroundImage: MemoryImage(
              base64Decode(widget.order.driverAvatar!.split(',').last),
            ),
          ),
        if (widget.order.miniApp['scheduled_at'] != null)
          Text(
            '${context.zos('scheduledRide')}: ${DateTime.tryParse('${widget.order.miniApp['scheduled_at']}')?.toLocal()}',
          ),
        if (eta != null)
          Text(
            '${context.zos('arrivalEstimate')}: $eta ${context.zos('minutes')}',
          ),
        if (error != null) Text(error!),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (phone.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
                icon: const Icon(Icons.call),
                label: Text(context.zos('call')),
              ),
            if (phone.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.https('wa.me', '/${taxiWhatsAppNumber(phone)}'),
                ),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('WhatsApp'),
              ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TaxiChat(
                    client: widget.client,
                    orderId: widget.order.id,
                    driver: widget.driver,
                  ),
                ),
              ),
              icon: const Icon(Icons.message_outlined),
              label: Text(context.zos('tripChat')),
            ),
            if (!widget.driver)
              TextButton.icon(
                onPressed: share,
                icon: const Icon(Icons.share_outlined),
                label: Text(context.zos('shareTrip')),
              ),
          ],
        ),
      ],
    );
  }
}

class TaxiChat extends StatefulWidget {
  const TaxiChat({
    super.key,
    required this.client,
    required this.orderId,
    required this.driver,
  });
  final ZosClient client;
  final int orderId;
  final bool driver;
  @override
  State<TaxiChat> createState() => _TaxiChatState();
}

class _TaxiChatState extends State<TaxiChat> {
  final message = TextEditingController();
  List<Map<String, dynamic>> messages = [];
  Timer? timer;
  String? error;
  bool sending = false;
  String get path =>
      '/zos/kss/taxi/${widget.driver ? 'driver/' : ''}${widget.orderId}/messages';
  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => read());
  }

  @override
  void dispose() {
    timer?.cancel();
    message.dispose();
    super.dispose();
  }

  Future<void> read() async {
    try {
      final data = await widget.client.call(path);
      if (mounted) {
        setState(
          () => messages = [
            for (final m in data['messages'] as List)
              Map<String, dynamic>.from(m),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> send() async {
    if (message.text.trim().isEmpty) return;
    setState(() => sending = true);
    try {
      await widget.client.call(
        path,
        method: 'POST',
        body: {'text': message.text.trim()},
      );
      message.clear();
      await read();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.zos('tripChat'))),
    body: SafeArea(
      child: Column(
        children: [
          if (error != null) Text(error!),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final m in messages)
                  Align(
                    alignment:
                        m['from'] == (widget.driver ? 'driver' : 'customer')
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text('${m['text']}'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: message,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      labelText: context.zos('tripChat'),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: sending ? null : send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class DriverPhotoButton extends StatefulWidget {
  const DriverPhotoButton({super.key, required this.client});
  final ZosClient client;
  @override
  State<DriverPhotoButton> createState() => _DriverPhotoButtonState();
}

class _DriverPhotoButtonState extends State<DriverPhotoButton> {
  bool busy = false;
  Future<void> upload() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (files.isEmpty) return;
      final bytes = <int>[];
      await for (final chunk in files.first.readAsByteStream()) {
        bytes.addAll(chunk);
        if (bytes.length > 250000) {
          throw const FormatException('Choose a photo smaller than 250 KB.');
        }
      }
      final extension = files.first.name.split('.').last.toLowerCase();
      await widget.client.call(
        '/zos/kss/taxi/driver/photo',
        method: 'PUT',
        body: {
          'avatar':
              'data:image/${extension == 'jpg' ? 'jpeg' : extension};base64,${base64Encode(bytes)}',
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.zos('save'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.zos('driverPhoto'),
    onPressed: busy ? null : upload,
    icon: const Icon(Icons.add_a_photo_outlined),
  );
}
