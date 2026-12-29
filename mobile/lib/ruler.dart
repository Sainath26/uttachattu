import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'look.dart';

/// A ruler dragged under a fixed pointer. Every mark is one step, each is felt
/// as it passes, and it always comes to rest on a mark.
class Ruler extends StatefulWidget {
  const Ruler({
    super.key,
    required this.value,
    required this.steps,
    required this.onChanged,
    required this.describe,
    this.every = 1,
    this.from = 0,
    this.mark,
  });

  /// Where the pointer is, in steps. May lie between two marks when it was set
  /// by something other than the ruler, such as a quarter of 250.
  final double value;
  final int steps;

  /// How much one step stands for, for the numbers under the marks.
  final int every;

  /// The number under the first mark.
  final int from;

  /// The words under a mark, where they are not simply its number.
  final String Function(int step)? mark;
  final void Function(int step) onChanged;

  /// What a step is called for a screen reader.
  final String Function(int step) describe;

  @override
  State<Ruler> createState() => _RulerState();
}

class _RulerState extends State<Ruler> {
  /// A few pieces are spread out, and grams sit closer together.
  double get gap => widget.steps <= 30 ? 26 : 12;
  int get major => widget.steps <= 30 ? 5 : 10;

  late final ScrollController scroll = ScrollController(
    initialScrollOffset: widget.value * gap,
  );
  late int last = widget.value.round();
  bool byCode = false;

  @override
  void didUpdateWidget(Ruler old) {
    super.didUpdateWidget(old);
    final resized = old.steps != widget.steps;
    if (!resized && (widget.value - old.value).abs() < 1e-9) return;
    if (!resized && widget.value == last) return; // the ruler itself moved
    last = widget.value.round();
    WidgetsBinding.instance.addPostFrameCallback((_) => follow(resized));
  }

  Future<void> follow(bool jump) async {
    if (!mounted || !scroll.hasClients) return;
    final place = widget.value * gap;
    byCode = true;
    if (jump || MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(place);
    } else {
      await scroll.animateTo(
        place,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    byCode = false;
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  bool moved(ScrollNotification note) {
    if (note is ScrollStartNotification && note.dragDetails != null) {
      byCode = false; // a finger takes over
    }
    if (note is! ScrollUpdateNotification || byCode) return true;
    final step = (note.metrics.pixels / gap).round().clamp(0, widget.steps);
    if (step == last) return true;
    // Fast drags pass several marks at once. The firmest of them is felt.
    final low = step < last ? step : last + 1;
    final high = step < last ? last - 1 : step;
    bool passes(int mark) => mark >= low && mark <= high;
    final parts = {0, widget.steps, widget.steps / 2};
    if (parts.any((mark) => mark == mark.round() && passes(mark.round()))) {
      Haptics.notchEnd();
    } else if ((high + widget.from) ~/ major * major - widget.from >= low) {
      Haptics.notchMajor();
    } else {
      Haptics.notch();
    }
    last = step;
    widget.onChanged(step);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: soft, height: 1);
    final here = widget.value.round();
    return Semantics(
      slider: true,
      value: widget.describe(here),
      increasedValue: widget.describe((here + 1).clamp(0, widget.steps)),
      decreasedValue: widget.describe((here - 1).clamp(0, widget.steps)),
      onIncrease: here < widget.steps ? () => widget.onChanged(here + 1) : null,
      onDecrease: here > 0 ? () => widget.onChanged(here - 1) : null,
      child: ExcludeSemantics(
        child: SizedBox(
          height: 64 + MediaQuery.textScalerOf(context).scale(13),
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              alignment: Alignment.topCenter,
              children: [
                ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (area) => const LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.black,
                      Colors.black,
                      Colors.transparent,
                    ],
                    stops: [0, .22, .78, 1],
                  ).createShader(area),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: moved,
                    child: ListView.builder(
                      controller: scroll,
                      scrollDirection: Axis.horizontal,
                      physics: _Rest(gap, () => widget.value * gap),
                      padding: EdgeInsets.symmetric(
                        horizontal: (box.maxWidth - gap) / 2,
                      ),
                      itemExtent: gap,
                      itemCount: widget.steps + 1,
                      itemBuilder: (_, step) {
                        final place = step + widget.from;
                        final large = place % major == 0;
                        return Column(
                          children: [
                            const SizedBox(height: 14),
                            Container(
                              width: large ? 3 : 2,
                              height: large
                                  ? 30
                                  : place * 2 % major == 0
                                  ? 22
                                  : 15,
                              decoration: BoxDecoration(
                                color: large ? leaf : line,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const Spacer(),
                            if (large)
                              SizedBox(
                                width: gap,
                                height:
                                    MediaQuery.textScalerOf(context).scale(13) +
                                    2,
                                child: OverflowBox(
                                  maxWidth: 80,
                                  child: Text(
                                    widget.mark?.call(step) ??
                                        '${place * widget.every}',
                                    style: style,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                // The pointer stays still while the ruler moves under it.
                IgnorePointer(
                  child: Container(
                    width: 6,
                    height: 50,
                    decoration: BoxDecoration(
                      color: mango,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: ink, width: 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets a flick run on, and then settles it on the nearest mark. A place set by
/// the app, which may lie between two marks, is left as it is.
class _Rest extends ScrollPhysics {
  const _Rest(
    this.gap,
    this.set, {
    super.parent = const ClampingScrollPhysics(),
  });
  final double gap;
  final double Function() set;

  @override
  _Rest applyTo(ScrollPhysics? ancestor) =>
      _Rest(gap, set, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics at, double velocity) {
    final free = super.createBallisticSimulation(at, velocity);
    if (velocity == 0 && (at.pixels - set()).abs() < .5) return null;
    final end = free?.x(double.infinity) ?? at.pixels;
    final mark = ((end / gap).round() * gap).clamp(
      at.minScrollExtent,
      at.maxScrollExtent,
    );
    if ((mark - at.pixels).abs() < .01) return null;
    return ScrollSpringSimulation(
      SpringDescription.withDampingRatio(mass: .5, stiffness: 90, ratio: 1.05),
      at.pixels,
      mark,
      velocity,
      tolerance: toleranceFor(at),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// The chosen number, large. Tapping it lets the shopper type instead.
class BigNumber extends StatefulWidget {
  const BigNumber({
    super.key,
    required this.text,
    required this.unit,
    required this.rest,
    required this.label,
    required this.onTyped,
  });
  final String text;
  final String unit;

  /// What it is a part of, such as "/ 250 g".
  final String rest;
  final String label;
  final void Function(int number) onTyped;

  @override
  State<BigNumber> createState() => _BigNumberState();
}

class _BigNumberState extends State<BigNumber> {
  late final field = TextEditingController(text: widget.text);
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (focus.hasFocus) {
        field.selection = TextSelection(
          baseOffset: 0,
          extentOffset: field.text.length,
        );
      } else {
        field.text = widget.text;
      }
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(BigNumber old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && field.text != widget.text) field.text = widget.text;
  }

  @override
  void dispose() {
    field.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              IntrinsicWidth(
                stepWidth: 1,
                child: TextField(
                  controller: field,
                  focusNode: focus,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  style: text.displayLarge?.copyWith(
                    fontSize: 60,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    letterSpacing: -2,
                    color: ink,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    semanticCounterText: widget.label,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(color: mango, width: 3),
                    ),
                  ),
                  onChanged: (typed) {
                    if (int.tryParse(typed) case final number?) {
                      widget.onTyped(number);
                    }
                  },
                  onTapOutside: (_) => focus.unfocus(),
                ),
              ),
              Text(
                widget.unit,
                style: text.headlineSmall?.copyWith(color: ink),
              ),
              const SizedBox(width: 6),
              if (!focus.hasFocus)
                ExcludeSemantics(
                  child: GestureDetector(
                    onTap: focus.requestFocus,
                    child: const Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: soft,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (widget.rest.isNotEmpty)
          Text(
            widget.rest,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: soft),
          ),
      ],
    );
  }
}
