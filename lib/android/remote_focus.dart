import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'android_theme.dart';

/// Unlike FocusNode.debugLabel, this identity survives release compilation.
class RemoteFocusNode extends FocusNode {
  RemoteFocusNode(this.id) : super(debugLabel: id);
  String id;
}

/// Dialog controls use the same visual axes, without inheriting the catalogue
/// registry or leaving the active route. Left/right never changes rows.
class RemoteDialogTraversalPolicy extends FocusTraversalPolicy {
  final readingOrder = ReadingOrderTraversalPolicy();
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => readingOrder.sortDescendants(descendants, currentNode);
  @override
  FocusNode? findFirstFocusInDirection(
    FocusNode currentNode,
    TraversalDirection direction,
  ) => findFirstFocus(currentNode, ignoreCurrentFocus: true);
  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final horizontal =
        direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    final sign =
        direction == TraversalDirection.left ||
            direction == TraversalDirection.up
        ? -1
        : 1;
    final rect = currentNode.rect;
    final candidates =
        <({FocusNode node, double main, double cross, bool aligned})>[];
    for (final node in currentNode.nearestScope!.traversalDescendants) {
      if (node == currentNode ||
          node is FocusScopeNode ||
          node.context == null) {
        continue;
      }
      final other = node.rect;
      final delta = other.center - rect.center;
      final main = (horizontal ? delta.dx : delta.dy) * sign;
      if (main < 1) continue;
      final aligned = horizontal
          ? other.top < rect.bottom - 1 && other.bottom > rect.top + 1
          : other.left < rect.right - 1 && other.right > rect.left + 1;
      candidates.add((
        node: node,
        main: main,
        cross: (horizontal ? delta.dy : delta.dx).abs(),
        aligned: aligned,
      ));
    }
    if (horizontal || candidates.any((c) => c.aligned)) {
      candidates.removeWhere((c) => !c.aligned);
    }
    candidates.sort((a, b) {
      final main = a.main.compareTo(b.main);
      return main == 0 ? a.cross.compareTo(b.cross) : main;
    });
    if (candidates.isNotEmpty) {
      final next = candidates.first.node;
      next.requestFocus();
      Scrollable.ensureVisible(next.context!, alignment: 0.5);
    }
    return true;
  }
}

/// Stable identities survive page rebuilds; disposed controls are never focused.
/// The view owns nodes, while this registry owns only references to live nodes.
class RemoteFocus {
  RemoteFocus({this.enabled = true, this.onSelected});
  final ValueChanged<String>? onSelected;

  /// Phones use normal touch/keyboard focus, without TV restoration or scrolling.
  final bool enabled;
  final Map<String, FocusNode> _nodes = {};
  String? last;
  bool _disposed = false;
  bool _scheduled = false;
  int _generation = 0;
  void register(String id, FocusNode node) => _nodes[id] = node;
  void unregister(String id, FocusNode node) {
    if (_nodes[id] == node) _nodes.remove(id);
  }

  void selected(String id) {
    last = id;
    onSelected?.call(id);
  }

  void restore(String? id, {String fallback = 'home'}) {
    if (!enabled) return;
    final generation = ++_generation;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || generation != _generation) return;
      final candidates = [_nodes[id], _nodes[fallback], ..._nodes.values];
      for (final node in candidates) {
        if (node != null && node.context != null && node.canRequestFocus) {
          node.requestFocus();
          Scrollable.ensureVisible(node.context!, alignment: 0.5);
          Future.microtask(() {
            if (generation == _generation) _scheduled = false;
          });
          return;
        }
      }
      _scheduled = false;
    });
  }

  void repair() {
    if (!enabled) return;
    if (_scheduled) return;
    if (_nodes.values.any(
      (node) => node.hasPrimaryFocus && node.canRequestFocus,
    )) {
      return;
    }
    restore(last);
  }

  void dispose() {
    _disposed = true;
    ++_generation;
    _nodes.clear();
  }
}

/// Remote navigation has no history-dependent reversal cache. Only mounted,
/// enabled controls participate; requesting focus also scrolls them into view.
class RemoteTraversalPolicy extends FocusTraversalPolicy {
  const RemoteTraversalPolicy(
    this.registry, {
    this.horizontalGroups = const [],
    this.verticalGroups = const [],
  });
  final RemoteFocus registry;
  final List<List<String>> horizontalGroups, verticalGroups;
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => descendants;

  @override
  FocusNode? findFirstFocusInDirection(
    FocusNode currentNode,
    TraversalDirection direction,
  ) => findFirstFocus(currentNode, ignoreCurrentFocus: true);

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final rect = currentNode.rect;
    final origin = rect.center;
    final id = currentNode is RemoteFocusNode ? currentNode.id : null;
    bool tile(FocusNode node) =>
        node is RemoteFocusNode && node.id.startsWith('title-');
    bool rail(FocusNode node) =>
        node is RemoteFocusNode &&
        verticalGroups.any((group) => group.contains(node.id));
    bool overlaps(Rect other, bool horizontal) => horizontal
        ? other.top < rect.bottom - 1 && other.bottom > rect.top + 1
        : other.left < rect.right - 1 && other.right > rect.left + 1;
    final horizontal =
        direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    final sign =
        direction == TraversalDirection.left ||
            direction == TraversalDirection.up
        ? -1
        : 1;
    // Distant controls in the rail and adjacent toolbar controls retain their
    // visual order even when geometric distance favours another part of the UI.
    for (final group in horizontal ? horizontalGroups : verticalGroups) {
      final index = group.indexOf(id ?? '');
      if (index < 0) continue;
      for (var i = index + sign; i >= 0 && i < group.length; i += sign) {
        final next = registry._nodes[group[i]];
        if (next == null ||
            next.context == null ||
            !next.canRequestFocus ||
            next.skipTraversal) {
          continue;
        }
        // A toolbar can wrap on a phone: never jump to another visual row.
        if (horizontal && !overlaps(next.rect, true)) continue;
        next.requestFocus();
        Scrollable.ensureVisible(next.context!, alignment: 0.5);
        return true;
      }
      if (!horizontal) return true;
    }
    final candidates =
        <({FocusNode node, double main, double cross, bool aligned})>[];
    for (final node in registry._nodes.values) {
      if (node == currentNode ||
          node.context == null ||
          !node.canRequestFocus ||
          node.skipTraversal) {
        continue;
      }
      // Up/down in content must never jump sideways into the distant rail.
      if (!horizontal && rail(node)) continue;
      final delta = node.rect.center - origin;
      final main = horizontal ? delta.dx : delta.dy;
      if (main * sign < 1) continue;
      final cross = horizontal ? delta.dy : delta.dx;
      candidates.add((
        node: node,
        main: main.abs(),
        cross: cross.abs(),
        aligned: overlaps(node.rect, horizontal),
      ));
    }
    // A full-width video row and its nested actions overlap the same
    // controls. Down from a filter enters the video, not its watched toggle.
    const filters = {
      'source-search',
      'source-clear',
      'source-season',
      'source-episode',
    };
    const hero = {
      'detail-resume',
      'trailer',
      'detail-description',
      'provider-filter',
    };
    bool row(String id) => id.startsWith('source-') && !filters.contains(id);
    if (!horizontal && id != null) {
      final adjacent = candidates.where((item) {
        final node = item.node;
        if (node is! RemoteFocusNode) return false;
        if (filters.contains(id)) {
          return sign > 0 ? row(node.id) : hero.contains(node.id);
        }
        if (hero.contains(id) && sign > 0) return filters.contains(node.id);
        if (row(id)) {
          return row(node.id) || sign < 0 && filters.contains(node.id);
        }
        return false;
      }).toList();
      if (adjacent.isNotEmpty) {
        candidates
          ..clear()
          ..addAll(adjacent);
      }
    }
    // A poster row/column never wraps diagonally to the next row/column.
    // The left edge is the route to the navigation rail; up from row one
    // returns to the toolbar. At the bottom/right edge focus stays put.
    if (tile(currentNode)) {
      final adjacent = candidates
          .where((c) => tile(c.node) && c.aligned)
          .toList();
      if (adjacent.isNotEmpty) {
        candidates
          ..clear()
          ..addAll(adjacent);
      } else if (direction == TraversalDirection.down ||
          direction == TraversalDirection.right) {
        return true;
      } else {
        candidates.removeWhere((c) => tile(c.node));
      }
    }
    if (candidates.any((c) => c.aligned)) {
      candidates.removeWhere((c) => !c.aligned);
    } else if (horizontal && !rail(currentNode)) {
      // Leaving a row is explicit: only its left edge may enter the rail.
      candidates.removeWhere(
        (c) => direction != TraversalDirection.left || !rail(c.node),
      );
    }
    if (candidates.isEmpty) return true;
    candidates.sort((a, b) {
      if (a.aligned && b.aligned) {
        final distance = a.main.compareTo(b.main);
        return distance != 0 ? distance : a.cross.compareTo(b.cross);
      }
      return (a.main * a.main + 4 * a.cross * a.cross).compareTo(
        b.main * b.main + 4 * b.cross * b.cross,
      );
    });
    final next = candidates.first.node;
    next.requestFocus();
    Scrollable.ensureVisible(next.context!, alignment: 0.5);
    return true;
  }
}

class RemoteButton extends StatefulWidget {
  const RemoteButton({
    required this.id,
    required this.focus,
    required this.onPressed,
    required this.child,
    this.onLongPress,
    this.selected = false,
    this.selectedBackground,
    this.selectedForeground,
    this.padding = const EdgeInsets.all(12),
    this.radius = 12,
    this.flat = false,
    this.tile = false,
    this.segment = false,
    this.alignment = Alignment.center,
    this.focusIndicatorBuilder,
    super.key,
  });
  final String id;
  final RemoteFocus focus;
  final VoidCallback? onPressed, onLongPress;
  final Widget child;
  final bool selected;
  final Color? selectedBackground, selectedForeground;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool flat, tile, segment;
  final AlignmentGeometry alignment;

  /// Draws the focus indicator inside the button in place of its outer outline.
  final Widget Function(BuildContext, bool)? focusIndicatorBuilder;
  @override
  State<RemoteButton> createState() => _RemoteButtonState();
}

class _RemoteButtonState extends State<RemoteButton> {
  late final node = RemoteFocusNode(widget.id);
  final buttonStates = WidgetStatesController();
  bool focused = false;
  bool pointerPressed = false;
  Timer? holdTimer;
  LogicalKeyboardKey? heldKey;
  bool openedMenu = false;

  void clearPress({bool rebuild = true}) {
    if (heldKey == null) return;
    holdTimer?.cancel();
    holdTimer = null;
    heldKey = null;
    openedMenu = false;
    FocusManager.instance.removeEarlyKeyEventHandler(finishPress);
    if (rebuild) setState(() {});
  }

  KeyEventResult startPress(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        !node.hasPrimaryFocus ||
        !const [
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.gameButtonA,
          LogicalKeyboardKey.space,
        ].contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (heldKey != null) return KeyEventResult.handled;
    setState(() => heldKey = event.logicalKey);
    // The menu takes focus while OK is still held. Consume its repeats and
    // release before they reach the newly focused menu action.
    FocusManager.instance.addEarlyKeyEventHandler(finishPress);
    holdTimer = Timer(kLongPressTimeout, openHeldMenu);
    return KeyEventResult.handled;
  }

  void openHeldMenu() {
    if (openedMenu || !node.hasPrimaryFocus || widget.onLongPress == null) {
      return;
    }
    holdTimer?.cancel();
    setState(() => openedMenu = true);
    widget.onLongPress!();
  }

  KeyEventResult finishPress(KeyEvent event) {
    if (event.logicalKey != heldKey) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) openHeldMenu();
    if (event is KeyUpEvent) {
      final activate =
          !openedMenu && node.hasPrimaryFocus && !event.synthesized;
      clearPress();
      if (activate) widget.onPressed?.call();
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    buttonStates.addListener(updatePointerPress);
    widget.focus.register(widget.id, node);
  }

  void updatePointerPress() {
    final pressed = buttonStates.value.contains(WidgetState.pressed);
    if (pointerPressed != pressed) setState(() => pointerPressed = pressed);
  }

  @override
  void didUpdateWidget(RemoteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.focus != widget.focus) {
      oldWidget.focus.unregister(oldWidget.id, node);
      node.id = widget.id;
      node.debugLabel = widget.id;
      widget.focus.register(widget.id, node);
    }
  }

  @override
  void dispose() {
    clearPress(rebuild: false);
    buttonStates.removeListener(updatePointerPress);
    buttonStates.dispose();
    widget.focus.unregister(widget.id, node);
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final outlineOnly =
        Theme.of(context).extension<RemoteFocusStyle>()?.outlineOnly ?? false;
    final highlightButton = focused && widget.focusIndicatorBuilder == null;
    final button = OutlinedButton(
      key: ValueKey('remote-${widget.id}'),
      focusNode: node,
      statesController: buttonStates,
      onPressed: widget.onPressed,
      onLongPress: widget.onLongPress,
      onFocusChange: (_) {
        if (!widget.focus.enabled || focused == node.hasPrimaryFocus) return;
        setState(() => focused = node.hasPrimaryFocus);
        if (!focused && !openedMenu) clearPress(rebuild: false);
        if (focused) {
          widget.focus.selected(widget.id);
          Scrollable.ensureVisible(context, alignment: 0.5);
        }
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: widget.padding,
        alignment: widget.alignment,
        overlayColor: outlineOnly && !widget.tile ? Colors.transparent : null,
        backgroundColor: highlightButton && !widget.tile && !outlineOnly
            ? colors.primary
            : widget.selected
            ? widget.selectedBackground ??
                  (widget.segment
                      ? colors.primary.withValues(alpha: 0.9)
                      : colors.primaryContainer)
            : widget.tile
            ? colors.surfaceContainer
            : widget.flat
            ? Colors.transparent
            : null,
        foregroundColor: highlightButton && !widget.tile && !outlineOnly
            ? colors.onPrimary
            : widget.selected
            ? widget.selectedForeground ??
                  (widget.segment ? colors.onPrimary : colors.primary)
            : colors.onSurface,
        side: BorderSide(
          color: highlightButton
              ? (widget.selectedBackground == colors.primary
                    ? colors.onSurface
                    : colors.primary)
              : widget.flat || widget.tile
              ? Colors.transparent
              : colors.outlineVariant,
          width: highlightButton ? 3 : 1,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        animationDuration:
            widget.focus.enabled || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : null,
      ),
      child: widget.tile
          ? DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(
                  color: focused ? colors.primary : Colors.transparent,
                  width: 3,
                ),
              ),
              child: widget.child,
            )
          : widget.focusIndicatorBuilder == null
          ? widget.child
          : Stack(
              alignment: Alignment.centerLeft,
              children: [
                widget.child,
                widget.focusIndicatorBuilder!(context, focused),
              ],
            ),
    );
    if (!widget.focus.enabled) return button;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final pressed = !openedMenu && (heldKey != null || pointerPressed);
    return AnimatedScale(
      scale: !widget.tile || !animate
          ? 1
          : pressed
          ? .985
          : focused
          ? 1.035
          : 1,
      duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOutCubic,
      child: widget.onLongPress == null
          ? button
          : Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: startPress,
              child: button,
            ),
    );
  }
}
