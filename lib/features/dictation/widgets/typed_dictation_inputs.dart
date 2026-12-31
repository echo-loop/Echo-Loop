/// 需要键盘输入的两种作答界面：整句输入与逐空输入。
library;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/dictation_attempt.dart';
import 'cloze_sentence.dart';
import 'english_keyboard.dart';

/// 桌面端切到当前句时自动聚焦输入框；触屏端会弹出键盘遮挡内容，由用户点按触发。
bool get _shouldFocusOnActivation => switch (defaultTargetPlatform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};

/// 在所在页面处于最前时聚焦 [node]，避免从设置弹窗等上层界面抢走焦点。
void _focusAfterBuild(State state, FocusNode node) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!state.mounted) return;
    if (ModalRoute.of(state.context)?.isCurrent ?? true) node.requestFocus();
  });
}

/// 整句输入框。
class FullDictationInput extends StatefulWidget {
  const FullDictationInput({
    super.key,
    required this.initialInput,
    required this.style,
    required this.isActive,
    required this.onChanged,
    required this.onSubmitted,
  });

  /// 防止异常粘贴产生超长文本，正常句子远低于该长度。
  static const int _maxInputLength = 1000;

  final String initialInput;
  final TextStyle style;

  /// 是否为当前句；分页会预先构建相邻句。
  final bool isActive;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  State<FullDictationInput> createState() => _FullDictationInputState();
}

class _FullDictationInputState extends State<FullDictationInput> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialInput,
  );
  final FocusNode _focusNode = FocusNode(debugLabel: 'full-dictation');

  @override
  void initState() {
    super.initState();
    if (widget.isActive && _shouldFocusOnActivation) {
      _focusAfterBuild(this, _focusNode);
    }
  }

  @override
  void didUpdateWidget(covariant FullDictationInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive && _shouldFocusOnActivation) {
      _focusAfterBuild(this, _focusNode);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );
    return Semantics(
      identifier: 'dictation-input',
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        style: widget.style,
        minLines: 3,
        maxLines: 6,
        // 不用多行键盘，回车键才会提交检查而不是换行。
        keyboardType: englishKeyboardConfig.keyboardType,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: englishKeyboardConfig.enableSuggestions,
        hintLocales: kEnglishHintLocales,
        autofillHints: null,
        smartQuotesType: SmartQuotesType.disabled,
        smartDashesType: SmartDashesType.disabled,
        inputFormatters: [
          LengthLimitingTextInputFormatter(FullDictationInput._maxInputLength),
        ],
        decoration: InputDecoration(
          hintText: l10n.dictationInputHint,
          filled: true,
          fillColor: colorScheme.surface,
          contentPadding: const EdgeInsets.all(AppSpacing.m),
          enabledBorder: border(colorScheme.outlineVariant, 1),
          focusedBorder: border(colorScheme.primary, 2),
        ),
        onChanged: widget.onChanged,
        onSubmitted: (_) => widget.onSubmitted(),
        // 点击播放等按钮时保留焦点，便于边听边写。
        onTapOutside: (_) {},
      ),
    );
  }
}

/// 逐空输入。
class TypedClozeInput extends StatefulWidget {
  const TypedClozeInput({
    super.key,
    required this.initialAttempt,
    required this.style,
    required this.isActive,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TypedClozeAttempt initialAttempt;
  final TextStyle style;

  /// 是否为当前句；分页会预先构建相邻句。
  final bool isActive;
  final void Function(int blankIndex, String answer) onChanged;
  final VoidCallback onSubmitted;

  @override
  State<TypedClozeInput> createState() => _TypedClozeInputState();
}

class _TypedClozeInputState extends State<TypedClozeInput> {
  static final RegExp _whitespace = RegExp(r'\s+');
  static const double _minBlankWidth = 56;
  static const double _maxBlankWidth = 180;

  /// 输入框左右内边距与光标占用的宽度。
  static const double _blankExtraWidth = 24;

  late final List<TextEditingController> _controllers = [
    for (final answer in widget.initialAttempt.answers)
      TextEditingController(text: answer),
  ];
  late final List<FocusNode> _focusNodes = [
    for (var i = 0; i < _controllers.length; i++)
      FocusNode(debugLabel: 'cloze-blank-$i'),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _focusFirstBlankOnDesktop();
  }

  @override
  void didUpdateWidget(covariant TypedClozeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) _focusFirstBlankOnDesktop();
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _focusFirstBlankOnDesktop() {
    if (!_shouldFocusOnActivation || _focusNodes.isEmpty) return;
    final emptyIndex = _firstEmptyBlank();
    _focusAfterBuild(this, _focusNodes[emptyIndex ?? 0]);
  }

  int? _firstEmptyBlank() {
    final index = _controllers.indexWhere(
      (controller) => controller.text.trim().isEmpty,
    );
    return index < 0 ? null : index;
  }

  /// 移到下一个空；已是最后一个时回到前面未填的空。没有可去的空时返回 false。
  bool _focusNextBlank(int index) {
    final target = index + 1 < _focusNodes.length
        ? index + 1
        : _firstEmptyBlank();
    if (target == null || target == index) return false;
    _focusNodes[target].requestFocus();
    return true;
  }

  /// 回车移到下一个空，全部填完才检查。
  void _handleSubmitted(int index) {
    if (!_focusNextBlank(index)) widget.onSubmitted();
  }

  /// 每个空只有一个单词，空格不作为内容，而是像 Tab 一样移到下一个空。
  void _handleChanged(int index, String value) {
    final controller = _controllers[index];
    final composing = controller.value.composing;
    // 输入法未上屏的拼写可能自带空格（如拼音分隔），等上屏后再处理。
    final isComposingWithSpace =
        composing.isValid && _whitespace.hasMatch(composing.textInside(value));
    if (isComposingWithSpace || !_whitespace.hasMatch(value)) {
      widget.onChanged(index, value);
      return;
    }
    final answer = value.replaceAll(_whitespace, '');
    controller.value = TextEditingValue(
      text: answer,
      selection: TextSelection.collapsed(offset: answer.length),
    );
    widget.onChanged(index, answer);
    _focusNextBlank(index);
  }

  double _blankWidth(BuildContext context, int index) {
    final painter = TextPainter(
      text: TextSpan(
        text: widget.initialAttempt.exercise.blanks[index].text,
        style: widget.style,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + _blankExtraWidth;
    painter.dispose();
    return width.clamp(_minBlankWidth, _maxBlankWidth).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final lastIndex = _controllers.length - 1;
    return ClozeSentence(
      exercise: widget.initialAttempt.exercise,
      style: widget.style,
      blankBuilder: (context, index) => SizedBox(
        width: _blankWidth(context, index),
        child: Semantics(
          identifier: 'dictation-blank-$index',
          label: l10n.dictationBlankLabel(index + 1),
          child: TextField(
            key: ValueKey('dictation-blank-$index'),
            controller: _controllers[index],
            focusNode: _focusNodes[index],
            style: widget.style.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
            textInputAction: index == lastIndex
                ? TextInputAction.done
                : TextInputAction.next,
            keyboardType: englishKeyboardConfig.keyboardType,
            autocorrect: false,
            enableSuggestions: englishKeyboardConfig.enableSuggestions,
            hintLocales: kEnglishHintLocales,
            autofillHints: null,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: colorScheme.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 10,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.outlineVariant),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.primary, width: 2),
              ),
            ),
            onChanged: (value) => _handleChanged(index, value),
            // 焦点由 _handleSubmitted 决定，不使用默认的“下一个”行为。
            onEditingComplete: () {},
            onSubmitted: (_) => _handleSubmitted(index),
            onTapOutside: (_) {},
          ),
        ),
      ),
    );
  }
}
