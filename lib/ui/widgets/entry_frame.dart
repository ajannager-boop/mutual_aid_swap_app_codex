import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'elver_feed.dart';
import 'language_picker.dart';
import 'platform_card.dart';

/// Keep all account controls in one scrollable area, including with a keyboard.
class EntryFrame extends StatelessWidget {
  const EntryFrame(
      {super.key,
      required this.child,
      this.signup = false,
      this.chooseLanguage = false});
  final Widget child;
  final bool signup, chooseLanguage;

  @override
  Widget build(BuildContext context) {
    final paper = feedSurface(context);
    final ink = feedForeground(context);
    final theme = Theme.of(context);
    final outline = OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide(color: AppColors.borderOf(context)));
    return Scaffold(
      backgroundColor: paper,
      body: SafeArea(child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 940;
        final card = Container(
          padding: EdgeInsets.all(wide
              ? 30
              : box.maxWidth < 360
                  ? 14
                  : 20),
          decoration: BoxDecoration(
              color: AppColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: AppColors.borderOf(context)),
              boxShadow: [
                BoxShadow(
                    color: feedInk.withOpacity(.055),
                    offset: const Offset(0, 10),
                    blurRadius: 28)
              ]),
          child: Theme(
              data: theme.copyWith(
                inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                    filled: true,
                    fillColor: AppColors.isDark(context)
                        ? AppColors.darkBackground
                        : const Color(0xfffaf9f5),
                    enabledBorder: outline,
                    focusedBorder: outline.copyWith(
                        borderSide: BorderSide(
                            color: AppColors.primaryOf(context), width: 1.6))),
                filledButtonTheme: FilledButtonThemeData(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff105b49),
                        foregroundColor: Colors.white,
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15)))),
              ),
              child: child),
        );
        return Center(
            child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              wide ? 36 : 12, wide ? 28 : 10, wide ? 36 : 12, 24),
          child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1050 : 490),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(
                    mainAxisAlignment: chooseLanguage
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      if (signup) BackButton(color: ink),
                      const Flexible(child: ElverWordmark()),
                      if (!chooseLanguage) ...[
                        const SizedBox(width: 8),
                        Expanded(
                            child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: LanguagePickerButton()))),
                      ],
                    ]),
                SizedBox(height: wide ? 28 : 12),
                if (wide)
                  Row(children: [
                    Expanded(
                        child: Column(children: [
                      const ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(22)),
                          child: FeedHero()),
                      if (!signup && !chooseLanguage) ...[
                        const SizedBox(height: 22),
                        const PlatformCard()
                      ],
                    ])),
                    const SizedBox(width: 36),
                    SizedBox(width: 430, child: card),
                  ])
                else ...[
                  if (!signup && MediaQuery.sizeOf(context).height > 610)
                    const ClipRRect(
                        borderRadius: BorderRadius.all(Radius.circular(18)),
                        child: FeedHero()),
                  if (!signup) const SizedBox(height: 10),
                  card,
                  if (!signup && !chooseLanguage) ...[
                    const SizedBox(height: 16),
                    const PlatformCard()
                  ],
                ],
              ])),
        ));
      })),
    );
  }
}
