import 'package:flutter/material.dart';

import 'client.dart';
import 'appearance.dart';
import 'strings.dart';
import 'theme.dart';

/// Which ZOS app an address opens.
/// admin: the owner-only admin panel at /admin.
enum ZosPart { office, customer, driver, bus, admin }

/// ZOS colours, words and reading direction for everything inside.
class ZosFrame extends StatelessWidget {
  const ZosFrame({
    super.key,
    required this.language,
    required this.child,
    this.dayNight = true,
    this.taxiu = false,
  });
  final ZosLanguage language;
  final Widget child;
  final bool dayNight;
  final bool taxiu;

  @override
  Widget build(BuildContext context) => ZosLocale(
    language: language,
    child: Directionality(
      textDirection: language.direction,
      child: ValueListenableBuilder<Brightness>(
        valueListenable: zosAppearance,
        builder: (context, brightness, _) => Theme(
          data: taxiu
              ? taxiuTheme(dayNight ? brightness : Brightness.light)
              : zosTheme(dayNight ? brightness : Brightness.light),
          child: child,
        ),
      ),
    ),
  );
}

/// A host can provide language selection outside the Transport screens.
class ZosLanguageControls extends InheritedWidget {
  const ZosLanguageControls({
    super.key,
    required super.child,
    this.visible = true,
  });

  final bool visible;

  static bool isVisible(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ZosLanguageControls>()
          ?.visible ??
      true;

  @override
  bool updateShouldNotify(ZosLanguageControls oldWidget) =>
      visible != oldWidget.visible;
}

/// English, Badini and Arabic buttons for light screens.
class ZosLanguageBar extends StatelessWidget {
  const ZosLanguageBar({
    super.key,
    required this.language,
    required this.onPick,
  });
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onPick;

  @override
  Widget build(BuildContext context) => !ZosLanguageControls.isVisible(context)
      ? const SizedBox.shrink()
      : Semantics(
          label: context.zos('language'),
          container: true,
          child: Wrap(
            spacing: 6,
            children: [
              for (final item in ZosLanguage.values)
                ChoiceChip(
                  key: ValueKey('zos-lang-${item.code}'),
                  label: Text(item.label),
                  selected: item == language,
                  showCheckmark: false,
                  selectedColor: ZosColors.yellow,
                  labelStyle: TextStyle(
                    color: item == language ? ZosColors.black : context.zosInk,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => onPick(item),
                ),
            ],
          ),
        );
}

/// A text field in the ZOS style.
class ZosField extends StatefulWidget {
  const ZosField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.controller,
    this.secret = false,
    this.phone = false,
    this.email = false,
    this.enabled = true,
    this.validator,
    this.hint,
    this.autofill,
    this.onSubmitted,
  });

  final String fieldKey;
  final String label;
  final TextEditingController controller;
  final bool secret;
  final bool phone;
  final bool email;
  final bool enabled;
  final String? Function(String value)? validator;
  final String? hint;
  final Iterable<String>? autofill;
  final VoidCallback? onSubmitted;

  @override
  State<ZosField> createState() => _ZosFieldState();
}

class _ZosFieldState extends State<ZosField> {
  late bool hidden = widget.secret;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      errorBuilder: zosValidationError,
      key: ValueKey('zos-field-${widget.fieldKey}'),
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: hidden,
      autofillHints: widget.autofill,
      keyboardType: widget.phone
          ? TextInputType.phone
          : (widget.email ? TextInputType.emailAddress : null),
      textDirection: widget.phone || widget.email || widget.secret
          ? TextDirection.ltr
          : null,
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
      style: const TextStyle(fontSize: 17),
      validator: (value) {
        final text = (value ?? '').trim();
        if (text.isEmpty) return context.zos('required');
        return widget.validator?.call(text);
      },
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.hint,
        helperMaxLines: 3,
        filled: true,
        fillColor: context.zosSurface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF7D8891), width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.zosInk, width: 2),
        ),
        suffixIcon: widget.secret
            ? IconButton(
                tooltip: context.zos(hidden ? 'showPassword' : 'hidePassword'),
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
              )
            : null,
      ),
    ),
  );
}

/// The big yellow button.
class ZosButton extends StatelessWidget {
  const ZosButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.dark = false,
    this.outlined = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool dark;
  final bool outlined;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const text = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
    final child = icon == null
        ? Text(label, textAlign: TextAlign.center)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22),
              const SizedBox(width: 10),
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          );
    if (outlined) {
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: context.zosInk,
          side: BorderSide(color: context.zosInk, width: 2),
          minimumSize: const Size(0, 56),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: shape,
          textStyle: text,
        ),
        child: child,
      );
    }
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: context.isTaxiu
            ? Theme.of(context).colorScheme.primary
            : dark
            ? ZosColors.black
            : ZosColors.yellow,
        foregroundColor: context.isTaxiu
            ? Theme.of(context).colorScheme.onPrimary
            : dark
            ? ZosColors.white
            : ZosColors.black,
        disabledBackgroundColor: context.zosLine,
        minimumSize: const Size(0, 56),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        shape: shape,
        textStyle: text,
      ),
      child: child,
    );
  }
}

/// A red-free notice line: black text on a pale panel.
class ZosNotice extends StatelessWidget {
  const ZosNotice(this.text, {super.key, this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: error
            ? Theme.of(context).colorScheme.errorContainer
            : context.zosGround,
        borderRadius: BorderRadius.circular(12),
        border: error
            ? const Border(left: BorderSide(color: Color(0xFFC8321F), width: 4))
            : null,
      ),
      child: Text(
        context.zosLabel(text),
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: error
              ? Theme.of(context).colorScheme.onErrorContainer
              : context.zosInk,
        ),
      ),
    ),
  );
}

/// The words of a ZOS refusal, or the general "cannot reach" text.
String zosReason(BuildContext context, Object error) => error is ZosError
    ? zosErrorText(ZosLocale.of(context), error.message, error.status)
    : context.zos('serverDown');

/// Older office adapters use plain Exceptions for server refusals.
String zosActionReason(BuildContext context, Object error) {
  if (error is ZosError) return zosReason(context, error);
  final message = '$error'.replaceFirst('Exception: ', '');
  final translated = context.zosLabel(message);
  return ZosLocale.of(context) == ZosLanguage.english || translated != message
      ? translated
      : context.zos('serverDown');
}

/// A cached validation error follows later language changes too.
Widget zosValidationError(BuildContext context, String error) => ZosText(
  error,
  style: Theme.of(
    context,
  ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
);

/// Phone number check shared by every form.
bool zosPhoneOk(String value) => RegExp(
  r'^\+?\d{7,20}$',
).hasMatch(value.replaceAll(RegExp(r'[\s\-()]'), ''));

bool zosGmailOk(String value) => RegExp(
  r'^[a-z0-9][a-z0-9.+_-]{0,63}@(gmail|googlemail)\.com$',
).hasMatch(value.trim().toLowerCase());

/// A centred column no wider than a phone, for sign-in screens.
class ZosNarrow extends StatelessWidget {
  const ZosNarrow({super.key, required this.children, this.width = 460});
  final List<Widget> children;
  final double width;

  @override
  Widget build(BuildContext context) => Align(
    alignment: MediaQuery.sizeOf(context).width < 600
        ? Alignment.topCenter
        : Alignment.center,
    child: SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 40),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// ZOS logo, name and language buttons, at the top of a sign-in screen.
class ZosSignInHeader extends StatelessWidget {
  const ZosSignInHeader({
    super.key,
    required this.title,
    required this.language,
    required this.onLanguage,
    this.subtitle,
    this.dayNight = true,
  });

  final String title;
  final String? subtitle;
  final bool dayNight;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage> onLanguage;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const ZosLogo(size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              context.zos('zosName'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: context.zosMuted,
              ),
            ),
          ),
        ],
      ),
      if (ZosLanguageControls.isVisible(context) ||
          dayNight && !ZosAppearanceHost.of(context)) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (ZosLanguageControls.isVisible(context))
              ZosLanguageBar(language: language, onPick: onLanguage),
            if (dayNight) const ZosAppearanceToggle(),
          ],
        ),
      ],
      const SizedBox(height: 24),
      Text(
        title,
        style: const TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 6),
        Text(
          subtitle!,
          style: TextStyle(fontSize: 16, color: context.zosMuted),
        ),
      ],
      const SizedBox(height: 24),
    ],
  );
}
