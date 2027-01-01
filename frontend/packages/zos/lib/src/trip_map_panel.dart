import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'strings.dart';
import 'theme.dart';
import 'vehicle_interaction.dart';

/// A resizable trip sheet. The map stays mounted above it, including web/native
/// platform views, so map controls remain visible and cannot intercept the sheet.
class ZosTripMapPanel extends StatefulWidget {
  const ZosTripMapPanel({
    super.key,
    required this.map,
    required this.child,
    this.title,
    this.initialExtent = .28,
    this.expandRequest = 0,
    this.collapseRequest = 0,
    this.desktopPanel = false,
  });

  final Widget map;
  final Widget child;
  final String? title;
  final double initialExtent;
  final int expandRequest, collapseRequest;
  final bool desktopPanel;

  @override
  State<ZosTripMapPanel> createState() => _ZosTripMapPanelState();
}

class _ZosTripMapPanelState extends State<ZosTripMapPanel>
    with SingleTickerProviderStateMixin {
  static const expanded = .88;
  late final extent = AnimationController(
    vsync: this,
    value: widget.initialExtent,
    duration: const Duration(milliseconds: 240),
  );
  final scroll = ScrollController();
  bool handlingPointer = false;

  @override
  void didUpdateWidget(ZosTripMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandRequest != widget.expandRequest) moveTo(expanded);
    if (oldWidget.collapseRequest != widget.collapseRequest) moveTo(0);
  }

  void handlePointer(bool active) {
    if (handlingPointer != active) setState(() => handlingPointer = active);
  }

  @override
  void dispose() {
    extent.dispose();
    scroll.dispose();
    super.dispose();
  }

  void moveTo(double value) =>
      extent.animateTo(value, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      if (widget.desktopPanel && size.maxWidth >= 760) {
        return Row(
          key: const ValueKey('taxiu-desktop-layout'),
          children: [
            SizedBox(
              width: 390,
              child: Material(
                color: context.zosSurface,
                child: SingleChildScrollView(
                  key: const ValueKey('zos-trip-sheet-scroll'),
                  controller: scroll,
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.title ?? context.zos('tripDetails'),
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 20),
                      widget.child,
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: KeyedSubtree(
                key: const ValueKey('transport-map-pane'),
                child: widget.map,
              ),
            ),
          ],
        );
      }
      final height = size.maxHeight;
      if (height <= 0) return const SizedBox.shrink();
      final handleHeight = math.min(widget.desktopPanel ? 58.0 : 72.0, height);
      final minimum = handleHeight / height;
      final maximum = math.max(minimum, expanded);
      final middle = widget.initialExtent.clamp(minimum, maximum);
      // Scaffolds remove keyboard insets from their body's MediaQuery after
      // resizing. The view still reports them, including inside the workspace.
      final keyboard = View.of(context).viewInsets.bottom > 0;
      void toggle() {
        if (keyboard) FocusManager.instance.primaryFocus?.unfocus();
        moveTo(
          keyboard || extent.value > (minimum + maximum) / 2 ? 0 : expanded,
        );
      }

      return AnimatedBuilder(
        animation: extent,
        child: widget.map,
        builder: (context, map) {
          final fraction = keyboard
              ? maximum
              : extent.value.clamp(minimum, maximum);
          final isExpanded = fraction > (minimum + maximum) / 2;
          final isCollapsed = fraction <= minimum + .001;
          final action = context.zos(
            isExpanded ? 'collapseTripDetails' : 'expandTripDetails',
          );
          return Column(
            key: const ValueKey('zos-taxi-map-layout'),
            children: [
              Expanded(
                child: KeyedSubtree(
                  key: const ValueKey('transport-map-pane'),
                  child: IgnorePointer(
                    ignoring: handlingPointer,
                    child: VehicleInteraction(
                      enabled: !handlingPointer,
                      child: map!,
                    ),
                  ),
                ),
              ),
              SizedBox(
                key: const ValueKey('zos-trip-sheet'),
                height: height * fraction,
                child: Material(
                  elevation: 10,
                  color: context.zosSurface,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  child: Column(
                    children: [
                      Semantics(
                        button: true,
                        label: action,
                        hint: context.zos('slideTripDetails'),
                        onTap: toggle,
                        excludeSemantics: true,
                        child: Listener(
                          onPointerDown: (_) => handlePointer(true),
                          onPointerUp: (_) => handlePointer(false),
                          onPointerCancel: (_) => handlePointer(false),
                          child: GestureDetector(
                            key: const ValueKey('zos-trip-sheet-handle'),
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: (_) {
                              extent.stop();
                              if (keyboard) extent.value = maximum;
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            onVerticalDragUpdate: (event) {
                              extent.value =
                                  (extent.value.clamp(minimum, maximum) -
                                          event.delta.dy / height)
                                      .clamp(minimum, maximum);
                            },
                            onVerticalDragEnd: (event) {
                              handlePointer(false);
                              final speed = event.primaryVelocity ?? 0;
                              final stops = [minimum, middle, maximum];
                              final target = speed.abs() > 600
                                  ? (speed > 0 ? minimum : maximum)
                                  : stops.reduce(
                                      (a, b) =>
                                          (extent.value - a).abs() <=
                                              (extent.value - b).abs()
                                          ? a
                                          : b,
                                    );
                              moveTo(
                                target == minimum
                                    ? 0
                                    : target == maximum
                                    ? expanded
                                    : widget.initialExtent,
                              );
                            },
                            onVerticalDragCancel: () => handlePointer(false),
                            child: InkWell(
                              onTap: toggle,
                              child: SizedBox(
                                height: handleHeight,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 720,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 4,
                                            decoration: BoxDecoration(
                                              color: context.zosLine,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Flexible(
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    widget.title ??
                                                        context.zos(
                                                          'tripDetails',
                                                        ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Icon(
                                                  isExpanded
                                                      ? Icons
                                                            .keyboard_arrow_down
                                                      : Icons.keyboard_arrow_up,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: ExcludeFocus(
                          excluding: isCollapsed,
                          child: ExcludeSemantics(
                            excluding: isCollapsed,
                            child: SingleChildScrollView(
                              key: const ValueKey('zos-trip-sheet-scroll'),
                              controller: scroll,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 688,
                                  ),
                                  child: widget.child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
