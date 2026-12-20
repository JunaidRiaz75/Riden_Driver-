import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// Horizontal slide-to-confirm control — the driver must drag the thumb to
/// the end to trigger [onConfirm], rather than a single tap. Adds deliberate
/// friction to destructive/early-exit actions (e.g. "End trip early")
/// without changing what happens once confirmed.
class SwipeToConfirmButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onConfirm;

  const SwipeToConfirmButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onConfirm,
  });

  @override
  State<SwipeToConfirmButton> createState() => _SwipeToConfirmButtonState();
}

class _SwipeToConfirmButtonState extends State<SwipeToConfirmButton> {
  static const double _thumbSize = 40;
  double _dragX = 0;
  double _maxDrag = 0;
  bool _confirmed = false;

  void _onDragUpdate(DragUpdateDetails d) {
    if (_confirmed) return;
    setState(() {
      _dragX = (_dragX + d.delta.dx).clamp(0.0, _maxDrag);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    if (_confirmed) return;
    if (_maxDrag > 0 && _dragX >= _maxDrag * 0.9) {
      setState(() {
        _dragX = _maxDrag;
        _confirmed = true;
      });
      HapticFeedback.mediumImpact();
      widget.onConfirm();
      // Reset shortly after, in case the dialog that follows is cancelled
      // and the driver returns to this same screen.
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted) {
          setState(() {
            _dragX = 0;
            _confirmed = false;
          });
        }
      });
    } else {
      setState(() => _dragX = 0); // not far enough — snap back
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _maxDrag = (constraints.maxWidth - _thumbSize).clamp(
          0.0,
          double.infinity,
        );
        final progress = _maxDrag > 0 ? _dragX / _maxDrag : 0.0;
        return Container(
          height: 46.h,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: 0.07 + 0.07 * progress),
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(color: widget.color.withValues(alpha: 0.45)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Center(
                child: Text(
                  progress > 0.15 ? 'Keep sliding to confirm' : widget.label,
                  style: TextStyle(color: widget.color, fontSize: 12.sp),
                ),
              ),
              AnimatedPositioned(
                duration: _confirmed
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                left: 3 + _dragX,
                top: 3,
                bottom: 3,
                width: _thumbSize,
                child: GestureDetector(
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: _onDragEnd,
                  child: Container(
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(widget.icon, color: Colors.white, size: 18.sp),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
