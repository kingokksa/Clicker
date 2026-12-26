import 'package:fluent_ui/fluent_ui.dart';

class CoordPickerButton extends StatefulWidget {
  final bool region;
  final int? x;
  final int? y;
  final int? w;
  final int? h;
  final Future<(int, int)?> Function()? pickPoint;
  final Future<(int, int, int, int)?> Function()? pickArea;
  final ValueChanged<(int, int)>? onPoint;
  final ValueChanged<(int, int, int, int)>? onArea;
  final String placeholder;
  final bool enabled;
  final bool dense;

  const CoordPickerButton({
    super.key,
    this.region = false,
    this.x,
    this.y,
    this.w,
    this.h,
    this.pickPoint,
    this.pickArea,
    this.onPoint,
    this.onArea,
    this.placeholder = '选取位置',
    this.enabled = true,
    this.dense = false,
  });

  @override
  State<CoordPickerButton> createState() => _CoordPickerButtonState();
}

class _CoordPickerButtonState extends State<CoordPickerButton> {
  bool _busy = false;

  bool get _hasValue => widget.region
      ? (widget.w ?? 0) > 0 && (widget.h ?? 0) > 0
      : widget.x != null && widget.y != null;

  String get _label {
    if (!_hasValue) return widget.placeholder;
    if (widget.region) {
      return '${widget.x ?? 0}, ${widget.y ?? 0}  ${widget.w}×${widget.h}';
    }
    return '${widget.x}, ${widget.y}';
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (widget.region) {
        final result = await widget.pickArea?.call();
        if (result != null) widget.onArea?.call(result);
      } else {
        final result = await widget.pickPoint?.call();
        if (result != null) widget.onPoint?.call(result);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pickerAvailable = widget.region
        ? widget.pickArea != null
        : widget.pickPoint != null;
    final canPick = widget.enabled && !_busy && pickerAvailable;
    return Button(
      onPressed: canPick ? _pick : null,
      style: widget.dense
          ? ButtonStyle(
              padding: WidgetStateProperty.all(
                const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
            )
          : null,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (_busy)
          const SizedBox(
            width: 12,
            height: 12,
            child: ProgressRing(strokeWidth: 2),
          )
        else
          Icon(
            widget.region ? FluentIcons.crop : FluentIcons.map_pin,
            size: widget.dense ? 12 : 13,
          ),
        const SizedBox(width: 5),
        Text(_label, style: TextStyle(fontSize: widget.dense ? 11 : 12)),
      ]),
    );
  }
}
