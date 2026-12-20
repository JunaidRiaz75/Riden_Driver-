import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// A row of individual digit boxes (48 x 56 dp each): the code reads as
/// separate cells, typing auto-advances, backspace steps back, a pasted code
/// fills the row.
///
/// The cells are drawn from [value]; typing goes through one invisible,
/// standard text input behind them (the same approach as pin-code fields, and
/// the only one soft keyboards handle reliably for backspace and one-time-code
/// autofill). Tapping a cell focuses it.
///
/// Set [shakeTrigger] to a new number to shake the boxes (3 oscillations,
/// 400 ms, skipped with reduced motion) - used for a wrong code.
class OtpPinInput extends StatefulWidget {
  const OtpPinInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.length = 4,
    this.enabled = true,
    this.hasError = false,
    this.autofocus = true,
    this.shakeTrigger = 0,
  }) : assert(length > 0);

  final String value;
  final ValueChanged<String> onChanged;
  final int length;
  final bool enabled;
  final bool hasError;
  final bool autofocus;
  final int shakeTrigger;

  @override
  State<OtpPinInput> createState() => _OtpPinInputState();
}

class _OtpPinInputState extends State<OtpPinInput>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _text;
  late final FocusNode _focus;
  late final AnimationController _shake;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.value);
    _focus = FocusNode()..addListener(() => setState(() {}));
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    // Three left-right oscillations that settle back at rest.
    const a = 0.05;
    const xs = <double>[0, -a, a, -a, a, -a, a, 0];
    _offset = TweenSequence<Offset>([
      for (var i = 0; i < xs.length - 1; i++)
        TweenSequenceItem(
          tween: Tween(begin: Offset(xs[i], 0), end: Offset(xs[i + 1], 0))
              .chain(CurveTween(curve: Curves.easeInOut)),
          weight: 1,
        ),
    ]).animate(_shake);
  }

  @override
  void didUpdateWidget(OtpPinInput old) {
    super.didUpdateWidget(old);
    if (widget.value != _text.text) {
      _text.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
    if (widget.shakeTrigger != old.shakeTrigger &&
        !ArsbMotion.reduced(context)) {
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _changed(String value) {
    if (value.length > widget.value.length) ArsbHaptics.selection();
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final digits = widget.value;
    final active = _focus.hasFocus ? digits.length.clamp(0, widget.length - 1) : -1;

    final boxes = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < widget.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          _Cell(
            digit: i < digits.length ? digits[i] : null,
            focused: i == active && widget.enabled,
            error: widget.hasError,
            enabled: widget.enabled,
            palette: p,
          ),
        ],
      ],
    );

    return Semantics(
      textField: true,
      enabled: widget.enabled,
      label: l10n.riskCodeSemantics(widget.length),
      value: l10n.riskDigitsEntered(digits.length, widget.length),
      onTap: widget.enabled ? _focus.requestFocus : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? () => _focus.requestFocus() : null,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // A longer code on a narrow phone scales down instead of clipping.
            SlideTransition(
              position: _offset,
              child: FittedBox(fit: BoxFit.scaleDown, child: boxes),
            ),
            // The real input: tiny, invisible, but focusable and autofillable.
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  autofocus: widget.autofocus,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  enableInteractiveSelection: false,
                  showCursor: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(widget.length),
                  ],
                  onChanged: _changed,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.digit,
    required this.focused,
    required this.error,
    required this.enabled,
    required this.palette,
  });

  final String? digit;
  final bool focused;
  final bool error;
  final bool enabled;
  final ArsbPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final Color border = error
        ? p.error
        : focused
        ? p.link
        : digit != null
        ? p.onSurfaceVariant
        : p.outline;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: 48,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: (focused || error) ? 2 : 1.5),
      ),
      child: Text(
        digit ?? '',
        // The digit must stay inside its 48 x 56 box at any text size.
        textScaler: TextScaler.noScaling,
        style: ArsbType.titleLarge(
          enabled ? p.onSurface : p.onSurfaceVariant,
        ),
      ),
    );
  }
}
