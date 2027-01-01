import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'app_language.dart';
import 'kss_design.dart';
import 'kss_session.dart';
import 'zos_help_center.dart';

class KssAccountPage extends StatefulWidget {
  const KssAccountPage({
    super.key,
    required this.session,
    required this.onOpenApp,
    required this.onFavorites,
    this.onWallet,
  });
  final KssSession session;
  final ValueChanged<String> onOpenApp;
  final VoidCallback onFavorites;
  final VoidCallback? onWallet;
  @override
  State<KssAccountPage> createState() => _KssAccountPageState();
}

class _KssAccountPageState extends State<KssAccountPage> {
  KssSession get session => widget.session;
  Future<void> edit() async {
    final name = TextEditingController(text: '${session.user?['name'] ?? ''}');
    String? photo = session.user?['avatar'];
    String? error;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(tr('Edit profile')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _avatar(photo, large: true),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final picked = await FilePicker.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                          );
                          if (picked.isEmpty) return;
                          final file = picked.first;
                          final bytes = <int>[];
                          await for (final chunk in file.readAsByteStream()) {
                            bytes.addAll(chunk);
                            if (bytes.length > 250000) {
                              if (context.mounted) {
                                set(
                                  () => error = tr(
                                    'Choose a photo smaller than 250 KB.',
                                  ),
                                );
                              }
                              return;
                            }
                          }
                          final extension = file.name
                              .split('.')
                              .last
                              .toLowerCase();
                          if (context.mounted) {
                            set(
                              () => photo =
                                  'data:image/${extension == 'jpg' ? 'jpeg' : extension};base64,${base64Encode(bytes)}',
                            );
                          }
                        },
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(tr('Change photo')),
                ),
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: tr('Full name')),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        await session.client.call(
                          '/zos/kss/superapp/profile',
                          method: 'PUT',
                          body: {'name': name.text.trim(), 'avatar': photo},
                        );
                        await session.refresh();
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted) {
                          set(() => error = tr(e.toString()));
                        }
                      } finally {
                        if (context.mounted) set(() => busy = false);
                      }
                    },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    name.dispose();
  }

  Future<void> activity(bool orders) async {
    if (!await session.signIn(context)) return;
    try {
      final data = await session.client.call('/zos/kss/superapp/activity');
      if (!mounted) return;
      final rows = kssRows(
        data['activity'],
      ).where((row) => (row['kind'] == 'order') == orders).toList();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: Text(tr(orders ? 'My orders' : 'My bookings')),
            ),
            body: KssPageBody(
              children: [
                if (rows.isEmpty)
                  const KssEmpty('Nothing here yet. Please check again soon.'),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: KssCard(
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenApp('${row['app_id']}');
                      },
                      child: Row(
                        children: [
                          KssIllustration(
                            row['kind'] == 'taxi'
                                ? 0
                                : row['kind'] == 'flight'
                                ? 3
                                : 6,
                            size: 52,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${row['title']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(tr('${row['status']}')),
                                Text(
                                  '${row['created_at']}'.split('T').first,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (row['amount_iqd'] != null)
                            Text(
                              kssAmount(row['amount_iqd']),
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) kssError(context, e);
    }
  }

  Future<void> security() async {
    final current = TextEditingController(), password = TextEditingController();
    String? error;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(tr('Change password')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('Current password')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('New password')),
              ),
              if (error != null) Text(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        await session.client.call(
                          '/zos/kss/superapp/password',
                          method: 'POST',
                          body: {
                            'current': current.text,
                            'password': password.text,
                          },
                        );
                        session.client.forget();
                        await session.refresh();
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted) {
                          set(() => error = tr(e.toString()));
                        }
                      } finally {
                        if (context.mounted) set(() => busy = false);
                      }
                    },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    current.dispose();
    password.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final user = session.user;
      return KssPageBody(
        title: 'My account',
        children: [
          KssCard(
            child: Row(
              children: [
                _avatar(user?['avatar'], large: true),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user == null ? tr('Welcome to KSS') : '${user['name']}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (user != null) ...[
                        if (user['phone'] != null)
                          Text(
                            '${user['phone']}',
                            textDirection: TextDirection.ltr,
                          ),
                        if (user['email'] != null)
                          Text(
                            '${user['email']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: user == null
                            ? () => session.signIn(context)
                            : edit,
                        child: Text(
                          tr(user == null ? 'Sign in' : 'Edit profile'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (user != null)
            Row(
              children: [
                _count('My bookings', user['bookings'], () => activity(false)),
                const SizedBox(width: 8),
                _count('My orders', user['orders'], () => activity(true)),
                const SizedBox(width: 8),
                _count(
                  'Favorites',
                  session.favorites.length,
                  widget.onFavorites,
                ),
              ],
            ),
          const SizedBox(height: 18),
          _row(
            Icons.calendar_month_outlined,
            'My bookings',
            () => activity(false),
          ),
          _row(Icons.shopping_bag_outlined, 'My orders', () => activity(true)),
          _row(
            Icons.favorite_border,
            'Favorite applications',
            widget.onFavorites,
          ),
          _row(
            Icons.credit_card,
            'Payment methods',
            widget.onWallet ?? () => session.show(3),
          ),
          _row(
            Icons.history,
            'Transaction history',
            widget.onWallet ?? () => session.show(3),
          ),
          const SizedBox(height: 12),
          KssCard(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.language, color: kssBlue),
                    const SizedBox(width: 14),
                    Expanded(child: Text(tr('Language'))),
                    const LanguageSelector(compact: false),
                  ],
                ),
                const Divider(height: 1),
                Row(
                  children: [
                    const Icon(Icons.brightness_6_outlined, color: kssBlue),
                    const SizedBox(width: 14),
                    Expanded(child: Text(tr('Appearance'))),
                    DropdownButton<String>(
                      value: zosAppearance.mode,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final mode in ['system', 'day', 'night'])
                          DropdownMenuItem(
                            value: mode,
                            child: Text(
                              tr(
                                {
                                  'system': 'System',
                                  'day': 'Light',
                                  'night': 'Dark',
                                }[mode]!,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        zosAppearance.setMode(value);
                        if (user != null) {
                          session
                              .updatePreferences({'appearance': value})
                              .catchError((Object e) {
                                if (context.mounted) kssError(context, e);
                              });
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (user != null) _row(Icons.lock_outline, 'Security', security),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: ZosHelpButton(),
          ),
          if (user != null)
            _row(Icons.logout, 'Logout', () async {
              try {
                if (await kssConfirm(
                  context,
                  'Logout',
                  tr('Sign out of your KSS account?'),
                )) {
                  await session.logout();
                }
              } catch (e) {
                if (context.mounted) kssError(context, e);
              }
            }),
        ],
      );
    },
  );
  Widget _row(IconData icon, String label, VoidCallback action) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: KssCard(
      padding: EdgeInsets.zero,
      onTap: action,
      child: ListTile(
        leading: Icon(icon, color: kssBlue),
        title: Text(tr(label)),
        trailing: const Icon(Icons.chevron_right, size: 20),
      ),
    ),
  );
  Widget _count(String title, Object? value, VoidCallback action) => Expanded(
    child: KssCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      onTap: action,
      child: Column(
        children: [
          Text(
            '${value ?? 0}',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: kssBlue,
            ),
          ),
          Text(
            tr(title),
            style: const TextStyle(fontSize: 11),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

Widget _avatar(String? source, {bool large = false}) {
  ImageProvider? image;
  try {
    if (source != null) {
      image = MemoryImage(base64Decode(source.split(',').last));
    }
  } catch (_) {}
  return CircleAvatar(
    radius: large ? 34 : 20,
    backgroundColor: kssBlue.withValues(alpha: .1),
    backgroundImage: image,
    child: image == null
        ? Icon(Icons.person_outline, color: kssBlue, size: large ? 34 : 22)
        : null,
  );
}

Future<void> kssNotifications(
  BuildContext context,
  KssSession session,
  ValueChanged<String> onOpen,
) async {
  if (!await session.signIn(context)) return;
  try {
    final result = await session.client.call('/zos/kss/superapp/notifications');
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: KssPageBody(
          title: 'Notifications',
          children: [
            if (kssRows(result['notifications']).isEmpty)
              const KssEmpty('No notifications yet.'),
            for (final row in kssRows(result['notifications']))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: KssCard(
                  onTap: '${row['app_id']}'.isEmpty
                      ? null
                      : () {
                          Navigator.pop(context);
                          onOpen('${row['app_id']}');
                        },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kssWords(row['title']),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(kssWords(row['text'])),
                      const SizedBox(height: 8),
                      Text(
                        '${row['created_at']}'.split('T').first,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    await session.client.call(
      '/zos/kss/superapp/notifications/seen',
      method: 'POST',
    );
    await session.refresh();
  } catch (e) {
    if (context.mounted) kssError(context, e);
  }
}
