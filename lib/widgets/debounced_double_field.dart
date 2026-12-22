import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DebouncedDoubleField extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int decimals;
  final String? suffix;
  final double? width;
  final bool isDark;
  final ValueChanged<double> onChanged;

  const DebouncedDoubleField({
    super.key,
    required this.value,
    this.min = 0,
    this.max = 100,
    this.decimals = 1,
    this.suffix,
    this.width,
    this.isDark = false,
    required this.onChanged,
  });

  @override
  State<DebouncedDoubleField> createState() => _DebouncedDoubleFieldState();
}

class _DebouncedDoubleFieldState extends State<DebouncedDoubleField> {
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
  void didUpdateWidget(DebouncedDoubleField oldWidget) {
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
    final field = TextField(
      controller: _controller,
      focusNode: _focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        suffixText: widget.suffix,
      ),
      onSubmitted: (_) => _commit(),
    );
    return widget.width == null ? field : SizedBox(width: widget.width, child: field);
  }
}
