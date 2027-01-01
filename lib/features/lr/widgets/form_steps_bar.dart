import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// One section of a long form, as shown in [FormStepsBar].
class FormStep {
  final String label;

  /// Its required fields are filled (optional sections: something entered).
  final bool done;

  /// A field in it failed the last save.
  final bool hasError;

  /// Nothing in it is required.
  final bool optional;

  const FormStep(
    this.label, {
    this.done = false,
    this.hasError = false,
    this.optional = false,
  });
}

/// The sections of a long form as numbered steps: a tick when done, red
/// when something in it needs fixing. Tapping one jumps to it; [current] is
/// the section on screen. Scrolls sideways on narrow screens, keeping the
/// current step in view.
class FormStepsBar extends StatefulWidget {
  final List<FormStep> steps;
  final int current;
  final ValueChanged<int> onTap;
  const FormStepsBar({
    super.key,
    required this.steps,
    required this.current,
    required this.onTap,
  });

  @override
  State<FormStepsBar> createState() => _FormStepsBarState();
}

class _FormStepsBarState extends State<FormStepsBar> {
  late final List<GlobalKey> _keys = [
    for (final _ in widget.steps) GlobalKey(),
  ];

  @override
  void didUpdateWidget(covariant FormStepsBar old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[widget.current].currentContext;
        if (ctx != null && mounted) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.steps.where((s) => s.done && !s.optional).length;
    final required = widget.steps.where((s) => !s.optional).length;
    return Container(
      decoration: const BoxDecoration(
        color: Glass.bar,
        border: Border(bottom: BorderSide(color: Glass.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '$done of $required done',
                style: const TextStyle(
                  fontSize: AppType.small,
                  fontWeight: FontWeight.w700,
                  color: AppColors.slate,
                ),
              ),
            ),
            for (var i = 0; i < widget.steps.length; i++)
              Padding(
                key: _keys[i],
                padding: const EdgeInsets.only(right: 8),
                child: _StepChip(
                  number: i + 1,
                  step: widget.steps[i],
                  current: i == widget.current,
                  onTap: () => widget.onTap(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StepChip extends StatelessWidget {
  final int number;
  final FormStep step;
  final bool current;
  final VoidCallback onTap;
  const _StepChip({
    required this.number,
    required this.step,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (Color badge, Widget mark) = step.hasError
        ? (
            AppColors.danger,
            const Icon(Icons.priority_high, size: 13, color: Colors.white),
          )
        : step.done
        ? (
            const Color(0xFF157A52),
            const Icon(Icons.check, size: 13, color: Colors.white),
          )
        : (
            current ? AppColors.plum : AppColors.slate,
            Text(
              '$number',
              style: const TextStyle(
                fontSize: AppType.small,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          );
    final state = step.hasError
        ? 'needs fixing'
        : step.done
        ? 'done'
        : (step.optional ? 'optional' : 'to fill');
    return Semantics(
      button: true,
      selected: current,
      label: 'Step $number, ${step.label}, $state',
      excludeSemantics: true,
      child: Material(
        color: current
            ? AppColors.plum.withValues(alpha: 0.10)
            : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: current ? AppColors.plum : AppColors.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badge,
                    shape: BoxShape.circle,
                  ),
                  child: mark,
                ),
                const SizedBox(width: 8),
                Text(
                  step.optional ? '${step.label} (optional)' : step.label,
                  style: TextStyle(
                    fontSize: AppType.small,
                    fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                    color: step.hasError
                        ? AppColors.danger
                        : (current ? AppColors.plum : AppColors.ink),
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
