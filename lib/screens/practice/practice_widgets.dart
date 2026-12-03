import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

class PracticePage extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget>? actions;
  const PracticePage({super.key, required this.title, required this.child, this.actions});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(top: false, child: Align(alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), child: child)))),
  );
}

class PracticeHeading extends StatelessWidget {
  final String title;
  final String description;
  const PracticeHeading(this.title, this.description, {super.key});
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 24),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800,
        letterSpacing: -.7, color: AppColors.forest)),
      const SizedBox(height: 8),
      Text(description, style: const TextStyle(fontSize: 15, height: 1.55, color: AppColors.textMedium)),
    ]));
}

class PracticeLink extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailing;
  const PracticeLink({super.key, required this.icon, required this.title,
    required this.subtitle, required this.onTap, this.trailing});
  @override
  Widget build(BuildContext context) => Material(color: Colors.transparent,
    child: InkWell(borderRadius: BorderRadius.circular(16), onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(child: Icon(icon, color: AppColors.green, size: 26)),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(subtitle, style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.textMedium)),
            if (trailing != null) ...[const SizedBox(height: 8), Text(trailing!,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.green))],
          ])),
          const SizedBox(width: 8),
          const ExcludeSemantics(child: Icon(Icons.chevron_right_rounded, color: AppColors.textMedium)),
        ]))));
}

class PracticeNotice extends StatelessWidget {
  final String text;
  final bool error;
  const PracticeNotice(this.text, {super.key, this.error = false});
  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true,
    child: Container(width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: error ? AppColors.redLight : AppColors.greenBackground,
        borderRadius: BorderRadius.circular(16)),
      child: Text(text, style: TextStyle(fontSize: 14, height: 1.5,
        color: error ? AppColors.redShadow : AppColors.forest))));
}
