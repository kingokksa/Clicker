import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

class DebouncedDoubleBox extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int decimals;
  final String? suffix;
  final double? width;
  final ValueChanged<double> onChanged;

  const DebouncedDoubleBox({
    super.key,
    required this.value,
    this.min = 0,
    this.max = 100,
    this.decimals = 1,
    this.suffix,
    this.width,
    required this.onChanged,
  });

  @override
  State<DebouncedDoubleBox> createState() => _DebouncedDoubleBoxState();
}

class _DebouncedDoubleBoxState extends State<DebouncedDoubleBox> {
  late TextEditingController _controller;
  late FocusNode _focusNode;

  String get _formatted => widget.value.toStringAsFixed(widget.decimals);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _formatted);
    _focusNode = FocusNode()..addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(DebouncedDoubleBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && widget.value != oldWidget.value) {
      _controller.text = _formatted;
    }
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus) _commit();
  }

  void _commit() {
    final v = double.tryParse(_controller.text);
    if (v == null) {
      _controller.text = _formatted;
      return;
    }
    final clamped = v.clamp(widget.min, widget.max);
    _controller.text = clamped.toStringAsFixed(widget.decimals);
    if (clamped != widget.value) widget.onChanged(clamped);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = TextBox(
      controller: _controller,
      focusNode: _focusNode,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      onSubmitted: (_) => _commit(),
    );
    if (widget.suffix == null) return SizedBox(width: widget.width, child: box);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(width: widget.width, child: box),
      const SizedBox(width: 6),
      Text(widget.suffix!, style: const TextStyle(fontSize: 12)),
    ]);
  }
}
