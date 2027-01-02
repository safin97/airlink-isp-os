import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:zos/zos.dart';

import 'api.dart';
import 'app_language.dart';
import 'app_workspace.dart';
import 'fib_payment_panel.dart';
import 'kss_apps.dart' show KssAppHeader;
import 'kss_flight_search.dart';
import 'kss_flight_connection.dart';
import 'kss_service_admin.dart';
import 'kss_qr_view.dart';

/// 1234567 → 1,234,567 IQD
String iqd(Object? value) {
  final digits = '${value ?? 0}'.split('.').first;
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '$out IQD';
}

String day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _when(Object? at) {
  final time = DateTime.tryParse('${at ?? ''}')?.toLocal();
  if (time == null) return '';
  return '${day(time)} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

String _reason(Object error) => error is ZosError
    ? tr(error.message)
    : tr('Something went wrong. Try again.');

/// Airports people from Kurdistan fly from and to most. Customers may also
/// type any other city.
const kssAirports = [
  'Erbil (EBL)',
  'Sulaymaniyah (ISU)',
  'Baghdad (BGW)',
  'Basra (BSR)',
  'Najaf (NJF)',
  'Istanbul (IST)',
  'Istanbul Sabiha (SAW)',
  'Antalya (AYT)',
  'Ankara (ESB)',
  'Dubai (DXB)',
  'Sharjah (SHJ)',
  'Abu Dhabi (AUH)',
  'Doha (DOH)',
  'Amman (AMM)',
  'Beirut (BEY)',
  'Cairo (CAI)',
  'Tehran (IKA)',
  'Riyadh (RUH)',
  'Jeddah (JED)',
  'Medina (MED)',
  'Frankfurt (FRA)',
  'Berlin (BER)',
  'Düsseldorf (DUS)',
  'Munich (MUC)',
  'Amsterdam (AMS)',
  'Stockholm (ARN)',
  'London (LHR)',
  'Paris (CDG)',
  'Vienna (VIE)',
];

/// Internal schedule search, office-confirmed quotes, payment and tickets.
class KssFlightsPage extends StatefulWidget {
  const KssFlightsPage({super.key, required this.app, this.client});
  final WorkspaceAppDefinition app;
  final ZosClient? client;

  @override
  State<KssFlightsPage> createState() => _KssFlightsPageState();
}

enum _Step { search, results, order, sign, sent }

class _KssFlightsPageState extends State<KssFlightsPage> {
  late final ZosClient client =
      widget.client ?? ZosClient(storageKey: 'zos.customer', base: Api.base);
  bool? open;
  String? configError;
  bool tickets = false;
  _Step step = _Step.search;
  String? problem;

  String from = '', to = '';
  DateTime? leave, back;
  bool roundTrip = false;
  int adults = 1, children = 0, infants = 0;
  String cabin = 'economy';
  Map<String, dynamic>? selectedOut, selectedIn;
  bool signForTickets = false;

  @override
  void initState() {
    super.initState();
    unawaited(loadConfig());
  }

  Future<void> loadConfig() async {
    setState(() {
      configError = null;
      open = null;
    });
    try {
      final data = await client.call('/zos/kss/flights/config');
      if (mounted) setState(() => open = data is Map && data['open'] == true);
    } catch (e) {
      if (mounted) setState(() => configError = _reason(e));
    }
  }

  bool get tripReady =>
      from.trim().length >= 2 &&
      to.trim().length >= 2 &&
      from.trim().toLowerCase() != to.trim().toLowerCase() &&
      leave != null &&
      (!roundTrip || back != null);

  Map<String, dynamic> get trip => {
    'origin': from.trim(),
    'destination': to.trim(),
    'departure_date': day(leave!),
    if (roundTrip) 'return_date': day(back!),
    'adults': adults,
    'children': children,
    'infants': infants,
    'cabin': cabin,
  };

  void orderIt({bool custom = false}) {
    if (custom) {
      selectedOut = null;
      selectedIn = null;
    }
    if (!tripReady) {
      setState(
        () => problem = tr('Choose where from, where to and the dates.'),
      );
      return;
    }
    setState(() {
      problem = null;
      signForTickets = false;
      step = client.signedIn ? _Step.order : _Step.sign;
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KssAppHeader(app: widget.app),
            const SizedBox(height: 16),
            ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.search),
                    label: Text(tr('Find flights')),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.airplane_ticket_outlined),
                    label: Text(tr('My tickets')),
                  ),
                ],
                selected: {tickets},
                onSelectionChanged: (v) => setState(() => tickets = v.first),
              ),
              const SizedBox(height: 20),
              if (problem != null) ...[
                Text(
                  problem!,
                  key: const ValueKey('kss-flights-problem'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 12),
              ],
              if (tickets)
                _MyTickets(
                  client: client,
                  onSignIn: () => setState(() {
                    tickets = false;
                    signForTickets = true;
                    step = _Step.sign;
                  }),
                )
              else
                switch (step) {
                  _Step.search =>
                    configError != null
                        ? Column(
                            children: [
                              Text(configError!),
                              TextButton(
                                onPressed: loadConfig,
                                child: Text(tr('Try again')),
                              ),
                            ],
                          )
                        : open == null
                        ? const Center(child: CircularProgressIndicator())
                        : open == false
                        ? Text(
                            tr('Flight tickets open soon.'),
                            key: const ValueKey('kss-flights-closed'),
                          )
                        : searchForm(),
                  _Step.results => KssFlightSearch(
                    client: client,
                    appId: widget.app.id,
                    trip: trip,
                    onBack: () => setState(() => step = _Step.search),
                    onRequest: () => orderIt(custom: true),
                    onSelected: (outbound, inbound) {
                      selectedOut = outbound;
                      selectedIn = inbound;
                      orderIt();
                    },
                  ),
                  _Step.sign => KssSignIn(
                    client: client,
                    onDone: () => setState(() {
                      tickets = signForTickets;
                      step = !signForTickets && tripReady
                          ? _Step.order
                          : _Step.search;
                    }),
                  ),
                  _Step.order => _OrderForm(
                    client: client,
                    trip: trip,
                    appId: widget.app.id,
                    selectedOut: selectedOut,
                    selectedIn: selectedIn,
                    onBack: () => setState(() => step = _Step.search),
                    onSent: () => setState(() => step = _Step.sent),
                  ),
                  _Step.sent => sent(),
                },
            ],
          ],
        ),
      ),
    ),
  );

  Widget sent() => Column(
    key: const ValueKey('kss-flights-sent'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Icon(Icons.check_circle_outline, size: 56, color: Colors.green),
      const SizedBox(height: 12),
      Text(
        tr('Your order is sent.'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          'The office checks the ticket and sends you the price. Then you pay with FIB in My tickets.',
        ),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: () => setState(() {
          tickets = true;
          step = _Step.search;
        }),
        child: Text(tr('My tickets')),
      ),
      TextButton(
        onPressed: () => setState(() => step = _Step.search),
        child: Text(tr('Order another flight')),
      ),
    ],
  );

  Widget searchForm() {
    Future<void> pick(bool isBack) async {
      final now = DateTime.now();
      final first = isBack && leave != null ? leave! : now;
      final chosenDay = await showDatePicker(
        context: context,
        firstDate: DateTime(first.year, first.month, first.day),
        lastDate: now.add(const Duration(days: 360)),
        initialDate: (isBack ? back : leave) ?? first,
      );
      if (chosenDay != null) {
        setState(() {
          if (isBack) {
            back = chosenDay;
          } else {
            leave = chosenDay;
            if (back != null && back!.isBefore(chosenDay)) back = null;
          }
        });
      }
    }

    Widget count(
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> set,
      String key,
    ) => Row(
      children: [
        Expanded(child: Text(tr(label))),
        IconButton(
          key: ValueKey('kss-flights-$key-less'),
          onPressed: value > min ? () => setState(() => set(value - 1)) : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Text(
          '$value',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        IconButton(
          key: ValueKey('kss-flights-$key-more'),
          onPressed: value < max ? () => setState(() => set(value + 1)) : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(tr('One way'))),
            ButtonSegment(value: true, label: Text(tr('Round trip'))),
          ],
          selected: {roundTrip},
          onSelectionChanged: (v) => setState(() => roundTrip = v.first),
        ),
        const SizedBox(height: 16),
        _PlaceField(
          initialValue: from,
          fieldKey: const ValueKey('kss-flights-from'),
          label: tr('From'),
          onChanged: (v) => setState(() => from = v),
        ),
        const SizedBox(height: 12),
        _PlaceField(
          initialValue: to,
          fieldKey: const ValueKey('kss-flights-to'),
          label: tr('To'),
          onChanged: (v) => setState(() => to = v),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('kss-flights-leave'),
              onPressed: () => pick(false),
              icon: const Icon(Icons.flight_takeoff),
              label: Text(leave == null ? tr('Departure date') : day(leave!)),
            ),
            if (roundTrip)
              OutlinedButton.icon(
                key: const ValueKey('kss-flights-back'),
                onPressed: () => pick(true),
                icon: const Icon(Icons.flight_land),
                label: Text(back == null ? tr('Return date') : day(back!)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        count('Adults (12+)', adults, 1, 9 - children, (v) {
          adults = v;
          if (infants > v) infants = v;
        }, 'adults'),
        count(
          'Children (2–11)',
          children,
          0,
          9 - adults,
          (v) => children = v,
          'children',
        ),
        count(
          'Babies (under 2)',
          infants,
          0,
          adults < 4 ? adults : 4,
          (v) => infants = v,
          'infants',
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: cabin,
          decoration: InputDecoration(
            labelText: tr('Class'),
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final (value, label) in [
              ('economy', 'Economy'),
              ('premium_economy', 'Premium economy'),
              ('business', 'Business'),
              ('first', 'First'),
            ])
              DropdownMenuItem(value: value, child: Text(tr(label))),
          ],
          onChanged: (v) => setState(() => cabin = v ?? 'economy'),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Search and book with AL Flight Ticket'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('kss-flights-search'),
                  onPressed: () {
                    if (!tripReady) {
                      setState(
                        () => problem = tr(
                          'Choose where from, where to and the dates.',
                        ),
                      );
                      return;
                    }
                    setState(() {
                      problem = null;
                      step = _Step.results;
                    });
                  },
                  icon: const Icon(Icons.search),
                  label: Text(tr('Search flights')),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('kss-flights-order'),
                  onPressed: () => orderIt(custom: true),
                  icon: const Icon(Icons.support_agent),
                  label: Text(tr('Ask the office to find a flight')),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'The office sends you the final price. You pay with FIB only after that.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A city or airport: suggestions from [kssAirports], or any text.
class _PlaceField extends StatelessWidget {
  const _PlaceField({
    this.initialValue = '',
    required this.fieldKey,
    required this.label,
    required this.onChanged,
  });
  final String initialValue;
  final Key fieldKey;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Autocomplete<String>(
    initialValue: TextEditingValue(text: initialValue),
    optionsBuilder: (value) {
      final text = value.text.trim().toLowerCase();
      if (text.isEmpty) return const Iterable<String>.empty();
      return kssAirports.where((a) => a.toLowerCase().contains(text));
    },
    onSelected: onChanged,
    fieldViewBuilder: (context, controller, focus, submit) => TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focus,
      onChanged: onChanged,
      onSubmitted: (_) => submit(),
      decoration: InputDecoration(
        labelText: label,
        hintText: tr('City or airport'),
        prefixIcon: const Icon(Icons.place_outlined),
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

class KssSignIn extends StatefulWidget {
  const KssSignIn({
    super.key,
    required this.client,
    required this.onDone,
    this.title = 'Sign in to order',
  });
  final String title;
  final ZosClient client;
  final VoidCallback onDone;

  @override
  State<KssSignIn> createState() => _KssSignInState();
}

class _KssSignInState extends State<KssSignIn> {
  final name = TextEditingController(),
      phone = TextEditingController(),
      password = TextEditingController();
  bool newAccount = false, busy = false;
  bool whatsappSignup = false,
      smsSignup = false,
      configLoading = true,
      configFailed = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    loadSignup();
  }

  Future<void> loadSignup() async {
    setState(() {
      configLoading = true;
      configFailed = false;
    });
    try {
      final data = await widget.client.call('/zos/customer/config');
      if (mounted) {
        setState(() {
          whatsappSignup = data['whatsapp_signup'] == true;
          smsSignup = data['sms_signup'] == true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => configFailed = true);
    } finally {
      if (mounted) setState(() => configLoading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [name, phone, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> send() async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final data = await widget.client.call(
        newAccount ? '/zos/customer/signup' : '/zos/customer/login',
        method: 'POST',
        body: {
          if (newAccount) 'name': name.text.trim(),
          if (!newAccount && phone.text.contains('@'))
            'email': phone.text.trim().toLowerCase()
          else
            'phone': phone.text.replaceAll(' ', ''),
          'password': password.text,
        },
      );
      widget.client.keep('${data['token']}');
      widget.onDone();
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      newAccount && (whatsappSignup || smsSignup)
      ? WhatsAppSignup(
          client: widget.client,
          language: ZosLanguage.fromCode(appLanguage.value.code),
          whatsappEnabled: whatsappSignup,
          smsEnabled: smsSignup,
          onDone: (_) => widget.onDone(),
          onBack: () => setState(() => newAccount = false),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(widget.title),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(tr('Use the same KSS account as Transport.')),
            const SizedBox(height: 16),
            if (newAccount) ...[
              TextField(
                key: const ValueKey('kss-flights-name'),
                controller: name,
                decoration: InputDecoration(
                  labelText: tr('Your name'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const ValueKey('kss-flights-phone'),
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: tr(
                  newAccount ? 'Phone number' : 'Phone number or Gmail',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('kss-flights-password'),
              controller: password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: tr('Password'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (problem != null) ...[
              const SizedBox(height: 8),
              Text(
                problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            if (newAccount && configLoading) const LinearProgressIndicator(),
            if (newAccount && configFailed)
              TextButton(onPressed: loadSignup, child: Text(tr('Try again'))),
            FilledButton(
              key: const ValueKey('kss-flights-sign-in'),
              onPressed: busy || (newAccount && (configLoading || configFailed))
                  ? null
                  : send,
              child: Text(tr(newAccount ? 'Make my account' : 'Sign in')),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() => newAccount = !newAccount),
              child: Text(
                tr(newAccount ? 'I have an account' : 'Make a new account'),
              ),
            ),
          ],
        );
}

class _Person {
  _Person(this.type);
  final String type;
  String title = 'mr';
  final given = TextEditingController(),
      family = TextEditingController(),
      passport = TextEditingController(),
      country = TextEditingController(text: 'IQ');
  DateTime? born, expires;
}

/// Selected published schedules or an office-assisted trip request.
class _OrderForm extends StatefulWidget {
  const _OrderForm({
    required this.client,
    required this.trip,
    required this.appId,
    this.selectedOut,
    this.selectedIn,
    required this.onBack,
    required this.onSent,
  });
  final ZosClient client;
  final String appId;
  final Map<String, dynamic>? selectedOut, selectedIn;
  final Map<String, dynamic> trip;
  final VoidCallback onBack, onSent;

  @override
  State<_OrderForm> createState() => _OrderFormState();
}

class _OrderFormState extends State<_OrderForm> {
  final form = GlobalKey<FormState>();
  final airline = TextEditingController(),
      number = TextEditingController(),
      departs = TextEditingController(),
      returnFlight = TextEditingController(),
      priceSeen = TextEditingController(),
      note = TextEditingController(),
      phone = TextEditingController();
  late final List<_Person> people = [
    for (var i = 0; i < (widget.trip['adults'] as int); i++) _Person('adult'),
    for (var i = 0; i < (widget.trip['children'] as int); i++) _Person('child'),
    for (var i = 0; i < (widget.trip['infants'] as int); i++) _Person('infant'),
  ];
  bool busy = false;
  String? problem;

  static final latin = RegExp(r"^[A-Za-z][A-Za-z' -]{0,39}$");

  String? needLatin(String? v) => latin.hasMatch((v ?? '').trim())
      ? null
      : tr('Write names in English letters, as in the passport.');

  @override
  void initState() {
    super.initState();
    for (final p in people) {
      p.passport.addListener(() => setState(() {}));
    }
  }

  Future<void> send() async {
    if (!form.currentState!.validate()) return;
    if (people.any((p) => p.born == null)) {
      setState(() => problem = tr('Choose the birth date of every passenger.'));
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await widget.client.call(
        '/zos/kss/flights/orders',
        method: 'POST',
        body: {
          'app_id': widget.appId,
          if (widget.selectedOut?['source_kind'] == 'google-flights')
            'google_selection': {
              'outbound': widget.selectedOut!['offer_token'],
              if (widget.selectedIn != null)
                'inbound': widget.selectedIn!['offer_token'],
            }
          else if (widget.selectedOut != null)
            'selection': {
              'outbound': {
                'id': widget.selectedOut!['id'],
                'version': widget.selectedOut!['version'],
              },
              if (widget.selectedIn != null)
                'inbound': {
                  'id': widget.selectedIn!['id'],
                  'version': widget.selectedIn!['version'],
                },
            },
          'trip': widget.trip,
          'flight': {
            'airline': airline.text.trim(),
            'flight_number': number.text.trim(),
            'departs': departs.text.trim(),
            'return_flight': returnFlight.text.trim(),
            'price_seen': priceSeen.text.trim(),
            'note': note.text.trim(),
          },
          'passengers': [
            for (final p in people)
              {
                'type': p.type,
                'title': p.title,
                'given_name': p.given.text.trim(),
                'family_name': p.family.text.trim(),
                'born_on': day(p.born!),
                if (p.passport.text.trim().isNotEmpty && p.expires != null)
                  'passport': {
                    'number': p.passport.text.trim().toUpperCase(),
                    'country': p.country.text.trim().toUpperCase(),
                    'expires_on': day(p.expires!),
                  },
              },
          ],
          if (phone.text.trim().isNotEmpty) 'phone': phone.text.trim(),
        },
      );
      widget.onSent();
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    TextEditingController c,
    String label,
    String key, {
    bool required = false,
    String? hint,
    String? Function(String?)? check,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey(key),
      controller: c,
      decoration: InputDecoration(
        labelText: tr(label),
        hintText: hint == null ? null : tr(hint),
        border: const OutlineInputBorder(),
      ),
      validator:
          check ??
          (required
              ? (v) => (v ?? '').trim().length < 2 ? tr('Fill this in.') : null
              : null),
    ),
  );

  Future<DateTime?> pickDate(DateTime? current, {bool future = false}) {
    final now = DateTime.now();
    return showDatePicker(
      context: context,
      firstDate: future ? now : DateTime(now.year - 110),
      lastDate: future ? DateTime(now.year + 15) : now,
      initialDate:
          current ?? (future ? now.add(const Duration(days: 365)) : now),
    );
  }

  Widget person(int i, _Person p) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${tr('Passenger')} ${i + 1} · ${tr(switch (p.type) {
              'adult' => 'Adult',
              'child' => 'Child',
              _ => 'Baby',
            })}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: p.title,
            decoration: InputDecoration(
              labelText: tr('Title'),
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final (value, label) in [
                ('mr', 'Mr'),
                ('ms', 'Ms'),
                ('mrs', 'Mrs'),
                ('miss', 'Miss'),
              ])
                DropdownMenuItem(value: value, child: Text(tr(label))),
            ],
            onChanged: (v) => setState(() => p.title = v ?? 'mr'),
          ),
          const SizedBox(height: 12),
          field(
            p.given,
            'First name (as in passport)',
            'kss-pax-$i-given',
            check: needLatin,
          ),
          field(
            p.family,
            'Last name (as in passport)',
            'kss-pax-$i-family',
            check: needLatin,
          ),
          OutlinedButton.icon(
            key: ValueKey('kss-pax-$i-born'),
            onPressed: () async {
              final d = await pickDate(p.born);
              if (d != null) setState(() => p.born = d);
            },
            icon: const Icon(Icons.cake_outlined),
            label: Text(p.born == null ? tr('Birth date') : day(p.born!)),
          ),
          const SizedBox(height: 12),
          field(
            p.passport,
            'Passport number (if you have it)',
            'kss-pax-$i-passport',
          ),
          if (p.passport.text.isNotEmpty || p.expires != null)
            Row(
              children: [
                SizedBox(
                  width: 110,
                  child: field(p.country, 'Country', 'kss-pax-$i-country'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(p.expires, future: true);
                        if (d != null) setState(() => p.expires = d);
                      },
                      child: Text(
                        p.expires == null
                            ? tr('Passport end date')
                            : day(p.expires!),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    return Form(
      key: form,
      child: Column(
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
            '${trip['origin']} → ${trip['destination']} · ${trip['departure_date']}'
            '${trip['return_date'] == null ? '' : ' ↔ ${trip['return_date']}'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          if (widget.selectedOut != null) ...[
            KssFlightCard(flight: widget.selectedOut!, selected: true),
            if (widget.selectedIn != null)
              KssFlightCard(flight: widget.selectedIn!, selected: true),
          ] else ...[
            Text(
              tr(
                'Tell the office your preferences. Airline and times are optional.',
              ),
            ),
            const SizedBox(height: 16),
            field(airline, 'Airline', 'kss-flights-airline'),
            field(number, 'Flight number (if shown)', 'kss-flights-number'),
            field(departs, 'Departure and arrival time', 'kss-flights-departs'),
            if (trip['return_date'] != null)
              field(
                returnFlight,
                'Return flight and time',
                'kss-flights-return',
              ),
          ],
          field(note, 'Note for the office', 'kss-flights-note'),
          field(
            phone,
            'Phone for the office (if not your account phone)',
            'kss-flights-contact',
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < people.length; i++) ...[
            person(i, people[i]),
            const SizedBox(height: 12),
          ],
          if (problem != null) ...[
            Text(
              problem!,
              key: const ValueKey('kss-flights-order-problem'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton.icon(
            key: const ValueKey('kss-flights-send'),
            onPressed: busy ? null : send,
            icon: const Icon(Icons.send),
            label: Text(tr('Request from manager')),
          ),
          const SizedBox(height: 8),
          Text(
            tr('You pay nothing now. The office sends you the price first.'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

String _statusWord(String status) => switch (status) {
  'requested' => 'The office is checking the price',
  'priced' => 'Price ready, pay with FIB',
  'price_ended' => 'The price ended, the office sends a new one',
  'creating' || 'pending' => 'Waiting for FIB',
  'paid' => 'Paid, the office is buying the ticket',
  'ticketed' => 'Ticket bought',
  'refused' => 'The office cannot get this ticket',
  'needs_refund' => 'The money will be returned',
  'payment_unknown' => 'Payment being checked',
  'refunded' => 'Money returned',
  'cancelled' => 'Cancelled',
  _ => status,
};

class _MyTickets extends StatefulWidget {
  const _MyTickets({required this.client, required this.onSignIn});
  final ZosClient client;
  final VoidCallback onSignIn;

  @override
  State<_MyTickets> createState() => _MyTicketsState();
}

class _MyTicketsState extends State<_MyTickets> {
  List<Map<String, dynamic>>? orders;
  String? problem;

  @override
  void initState() {
    super.initState();
    if (widget.client.signedIn) unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/flights/orders/mine');
      if (!mounted) return;
      setState(
        () => orders = [
          for (final o in (data['orders'] as List? ?? const []))
            Map<String, dynamic>.from(o as Map),
        ],
      );
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.client.signedIn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Sign in to see your tickets.')),
          const SizedBox(height: 12),
          FilledButton(onPressed: widget.onSignIn, child: Text(tr('Sign in'))),
        ],
      );
    }
    if (problem != null) return Text(problem!);
    final list = orders;
    if (list == null) return const Center(child: CircularProgressIndicator());
    if (list.isEmpty) return Text(tr('No flight orders yet.'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final o in list) ...[
          _OrderCard(key: ValueKey(o['id']), client: widget.client, order: o),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

/// One order: its state, and the FIB payment once the office sent a price.
class _OrderCard extends StatefulWidget {
  const _OrderCard({super.key, required this.client, required this.order});
  final ZosClient client;
  final Map<String, dynamic> order;

  @override
  State<_OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends State<_OrderCard> {
  late Map<String, dynamic> order = widget.order;
  Timer? timer;
  int? left;
  bool busy = false;
  String? problem;

  String get path => '/zos/kss/flights/orders/${order['id']}';

  @override
  void initState() {
    super.initState();
    watch();
  }

  void watch() {
    tick();
    timer?.cancel();
    if (order['status'] == 'pending') {
      timer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(check()),
      );
    }
  }

  void tick() {
    final deadline = DateTime.tryParse('${order['deadline'] ?? ''}');
    left = deadline?.difference(DateTime.now()).inSeconds;
  }

  Future<void> check() async {
    try {
      final data = await widget.client.call(path);
      if (!mounted) return;
      setState(() {
        order = Map<String, dynamic>.from(data as Map);
        tick();
      });
      if (order['status'] != 'pending') timer?.cancel();
    } catch (_) {}
  }

  Future<void> act(String what) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final data = await widget.client.call('$path/$what', method: 'POST');
      if (!mounted) return;
      setState(() => order = Map<String, dynamic>.from(data as Map));
      watch();
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = '${order['status']}';
    final trip = order['trip'] as Map? ?? const {};
    final flight = order['flight'] as Map? ?? const {};
    final checkout = order['checkout'] as Map?;
    final names = (order['passenger_names'] as List? ?? const []).join(', ');
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${trip['origin']} → ${trip['destination']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${trip['departure_date']}'
              '${trip['return_date'] == null ? '' : ' ↔ ${trip['return_date']}'}'
              ' · ${flight['airline']} ${flight['flight_number'] ?? ''}'
              ' · ${flight['departs']}',
            ),
            if (names.isNotEmpty) Text(names),
            for (final schedule in flight['schedules'] as List? ?? [])
              KssFlightCard(flight: Map<String, dynamic>.from(schedule as Map)),
            const SizedBox(height: 8),
            Text(
              tr(_statusWord(status)),
              key: ValueKey('kss-flight-status-$status'),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: status == 'ticketed' ? Colors.green : scheme.primary,
              ),
            ),
            if (order['detail'] != null) Text(tr('${order['detail']}')),
            if ((order['office_note'] ?? '').toString().isNotEmpty)
              Text('${tr('Office')}: ${order['office_note']}'),
            if (status == 'ticketed') ...[
              const SizedBox(height: 8),
              SelectableText(
                '${tr('Booking reference')}: ${order['booking_reference']}',
                key: const ValueKey('kss-flights-reference'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(tr('Show this code at the airline check-in.')),
            ],
            if (status == 'priced') ...[
              const SizedBox(height: 8),
              Text(
                iqd(order['amount']),
                key: const ValueKey('kss-flights-price'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (order['price_valid_until'] != null)
                Text(
                  '${tr('Price lasts until')} ${_when(order['price_valid_until'])}',
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey('kss-flights-pay'),
                onPressed: busy ? null : () => act('pay'),
                icon: const Icon(Icons.account_balance_wallet_outlined),
                label: Text(tr('Pay with FIB')),
              ),
            ],
            if (status == 'pending' && checkout != null) ...[
              const SizedBox(height: 12),
              FibPaymentPanel(
                username: '${flight['airline'] ?? ''}',
                amount: iqd(order['amount']),
                secondsLeft: left,
                link: (checkout['app_links'] as Map?)?['personal'] as String?,
                qr: qrImage('${checkout['qr_data'] ?? ''}'),
              ),
              if (checkout['code'] != null) ...[
                const SizedBox(height: 8),
                SelectableText(
                  '${tr('FIB code')}: ${checkout['code']}',
                  textAlign: TextAlign.center,
                ),
              ],
            ],
            if (problem != null)
              Text(problem!, style: TextStyle(color: scheme.error)),
            if ({
              'requested',
              'priced',
              'price_ended',
              'pending',
            }.contains(status))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('kss-flights-cancel'),
                  onPressed: busy ? null : () => act('cancel'),
                  child: Text(tr('Cancel order')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget qrImage(String qr) => qr.startsWith('data:image/png;base64,')
    ? KssQrBox(
        child: ColoredBox(
          color: Colors.white,
          child: Image.memory(
            base64Decode(qr.split(',')[1]),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.none,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      )
    : const SizedBox.shrink();

/// The owner's part: profit, and the customers' flight orders.
class KssFlightsAdmin extends StatefulWidget {
  const KssFlightsAdmin({
    super.key,
    required this.client,
    this.managerMode = false,
    this.appId,
  });
  final ZosClient client;
  final bool managerMode;
  final String? appId;

  @override
  State<KssFlightsAdmin> createState() => _KssFlightsAdminState();
}

class _KssFlightsAdminState extends State<KssFlightsAdmin> {
  Map<String, dynamic>? settings;
  List<Map<String, dynamic>> orders = [];
  final markup = TextEditingController(), fee = TextEditingController();
  bool enabled = false, busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = Map<String, dynamic>.from(
        await widget.client.call('/zos/kss/flights/settings') as Map,
      );
      final list = await widget.client.call(
        '/zos/kss/flights/orders${widget.appId == null ? '' : '?app_id=${Uri.encodeQueryComponent(widget.appId!)}'}',
      );
      if (!mounted) return;
      setState(() {
        fill(data);
        orders = [
          for (final o in (list['orders'] as List? ?? const []))
            Map<String, dynamic>.from(o as Map),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => message = _reason(e));
    }
  }

  void fill(Map<String, dynamic> data) {
    settings = data;
    markup.text = '${data['markup_percent']}';
    fee.text = '${data['fee_iqd']}';
    enabled = data['enabled'] == true;
  }

  /// The same sum the server makes: cost + profit % + fee, up to 250 IQD.
  int customerPrice(int cost) {
    final percent = double.tryParse('${settings?['markup_percent']}') ?? 0;
    final fee = settings?['fee_iqd'] as int? ?? 0;
    final total = cost * (1 + percent / 100) + fee;
    return ((total - 1e-6) / 250).ceil() * 250;
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final data = Map<String, dynamic>.from(
        await widget.client.call(
              '/zos/kss/flights/settings',
              method: 'PUT',
              body: {
                'markup_percent': markup.text.trim(),
                'fee_iqd': int.tryParse(fee.text.trim()) ?? 0,
                'enabled': enabled,
                'version': settings?['version'] ?? 0,
              },
            )
            as Map,
      );
      if (mounted) {
        setState(() {
          fill(data);
          message = tr('Saved.');
        });
      }
    } catch (e) {
      if (mounted) setState(() => message = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send(
    String id,
    String what, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      await widget.client.call(
        '/zos/kss/flights/orders/$id/$what',
        method: 'POST',
        body: body,
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => message = _reason(e));
    }
  }

  /// Asks for some text; returns the values, or null when cancelled.
  Future<List<String>?> ask(
    String title,
    List<(String, String)> fields, {
    String Function(List<String>)? preview,
  }) {
    final controllers = [
      for (final (_, start) in fields) TextEditingController(text: start),
    ];
    return showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr(title)),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < fields.length; i++) ...[
                  TextField(
                    key: ValueKey('kss-flights-ask-$i'),
                    controller: controllers[i],
                    onChanged: (_) => setDialog(() {}),
                    decoration: InputDecoration(
                      labelText: tr(fields[i].$1),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (preview != null)
                  Text(
                    preview([for (final c in controllers) c.text.trim()]),
                    key: const ValueKey('kss-flights-ask-preview'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              key: const ValueKey('kss-flights-ask-ok'),
              onPressed: () => Navigator.pop(context, [
                for (final c in controllers) c.text.trim(),
              ]),
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> price(Map<String, dynamic> o) async {
    final got = await ask(
      'Ticket price',
      [
        ('What the ticket costs you (IQD)', '${o['cost_iqd'] ?? ''}'),
        ('Price lasts (hours)', '12'),
        ('Note for the customer', ''),
      ],
      preview: (v) {
        final cost = int.tryParse(v[0].replaceAll(',', ''));
        return cost == null
            ? ''
            : '${tr('Customer pays')}: ${iqd(customerPrice(cost))}';
      },
    );
    if (got == null) return;
    await send('${o['id']}', 'price', {
      'cost_iqd': int.tryParse(got[0].replaceAll(',', '')) ?? 0,
      'valid_hours': int.tryParse(got[1]) ?? 12,
      'note': got[2],
    });
  }

  Future<void> withNote(
    Map<String, dynamic> o,
    String what,
    String title,
  ) async {
    final got = await ask(title, [('Note for the customer', '')]);
    if (got != null) await send('${o['id']}', what, {'note': got[0]});
  }

  Future<void> ticket(Map<String, dynamic> o) async {
    final got = await ask('Ticket bought', [
      ('Booking reference (PNR)', ''),
      ('Note for the customer', ''),
    ]);
    if (got != null) {
      await send('${o['id']}', 'ticket', {
        'booking_reference': got[0],
        'note': got[1],
      });
    }
  }

  Widget orderTile(Map<String, dynamic> o) {
    final status = '${o['status']}';
    final trip = o['trip'] as Map? ?? const {};
    final flight = o['flight'] as Map? ?? const {};
    final contact = o['contact'] as Map? ?? const {};
    return ExpansionTile(
      key: ValueKey('kss-flights-office-${o['id']}'),
      title: Text(
        '${trip['origin']} → ${trip['destination']} · ${trip['departure_date']}',
      ),
      subtitle: Text(
        '${tr(_statusWord(status))}'
        '${o['amount'] == null ? '' : ' · ${iqd(o['amount'])}'}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          [
            '${tr('Customer')}: ${contact['name'] ?? ''} · ${contact['phone'] ?? ''}',
            '${tr('Flight')}: ${flight['airline']} ${flight['flight_number'] ?? ''} · ${flight['departs']}',
            if ((flight['return_flight'] ?? '').toString().isNotEmpty)
              '${tr('Return')}: ${trip['return_date']} · ${flight['return_flight']}',
            '${tr('Class')}: ${trip['cabin']} · ${trip['adults']} / ${trip['children']} / ${trip['infants']}',
            if ((flight['price_seen'] ?? '').toString().isNotEmpty)
              '${tr('Customer fare reference')}: ${flight['price_seen']}',
            if ((flight['note'] ?? '').toString().isNotEmpty)
              '${tr('Note')}: ${flight['note']}',
            for (final p in (o['passengers'] as List? ?? const []))
              '• ${(p['title'] ?? '').toString().toUpperCase()} ${p['given_name']} ${p['family_name']}'
                  ' · ${p['type']} · ${p['born_on']}'
                  '${p['passport'] == null ? '' : ' · ${p['passport']['number']} ${p['passport']['country']} ${p['passport']['expires_on']}'}',
            if (o['cost_iqd'] != null)
              '${tr('Cost')}: ${iqd(o['cost_iqd'])} + ${o['markup_percent']}%',
            if (o['booking_reference'] != null)
              '${tr('Booking reference')}: ${o['booking_reference']}',
            if (o['detail'] != null) '${o['detail']}',
          ].join('\n'),
        ),
        for (final schedule
            in (o['flight'] as Map?)?['schedules'] as List? ?? [])
          KssFlightCard(flight: Map<String, dynamic>.from(schedule as Map)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if ({'requested', 'priced', 'price_ended'}.contains(status)) ...[
              FilledButton(
                key: const ValueKey('kss-flights-set-price'),
                onPressed: () => price(o),
                child: Text(tr('Send price')),
              ),
              OutlinedButton(
                onPressed: () => withNote(o, 'refuse', 'Refuse the order'),
                child: Text(tr('Refuse')),
              ),
            ],
            if (status == 'paid') ...[
              FilledButton(
                key: const ValueKey('kss-flights-ticket'),
                onPressed: () => ticket(o),
                child: Text(tr('Ticket bought')),
              ),
              OutlinedButton(
                onPressed: () => withNote(o, 'cannot-buy', 'Cannot buy'),
                child: Text(tr('Cannot buy')),
              ),
            ],
            if ({'needs_refund', 'payment_unknown'}.contains(status))
              OutlinedButton(
                onPressed: () => send('${o['id']}', 'refunded'),
                child: Text(tr('Money returned')),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return Card(
      key: const ValueKey('kss-flights-admin'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Flight tickets'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Customers choose published flights or request a trip in KSS. Confirm availability and send the final price before payment and ticket issuance.',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(tr('Manage flight schedules'))),
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: KssServicesAdmin(
                        client: widget.client,
                        appId: widget.appId ?? 'flights',
                      ),
                    ),
                  ),
                ),
              ),
              icon: const Icon(Icons.event_note),
              label: Text(tr('Manage flight schedules')),
            ),
            const SizedBox(height: 16),
            if (!widget.managerMode) KssFlightConnection(client: widget.client),
            if (s == null && message == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (s != null && s['fib_ready'] != true)
                Text(
                  tr('FIB is not set up. Set it up in Payment setup first.'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (!widget.managerMode) ...[
                SwitchListTile(
                  key: const ValueKey('kss-flights-enabled'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Open flight orders for customers')),
                  value: enabled,
                  onChanged: (v) => setState(() => enabled = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('kss-flights-markup'),
                        controller: markup,
                        decoration: InputDecoration(
                          labelText: tr('Profit %'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('kss-flights-fee'),
                        controller: fee,
                        decoration: InputDecoration(
                          labelText: tr('Service fee (IQD)'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    key: const ValueKey('kss-flights-save'),
                    onPressed: busy ? null : save,
                    child: Text(tr('Save')),
                  ),
                ),
              ],
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!, key: const ValueKey('kss-flights-message')),
              ],
              const Divider(height: 32),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Flight orders'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Refresh'),
                    onPressed: load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (orders.isEmpty)
                Text(tr('No flight orders yet.'))
              else
                for (final o in orders) orderTile(o),
            ],
          ],
        ),
      ),
    );
  }
}
