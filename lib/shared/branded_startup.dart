// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'jmc_logo.dart';
import 'jmc_theme.dart';

class BrandedStartup extends StatelessWidget {
  const BrandedStartup({super.key, required this.onLogoPainted});

  final VoidCallback onLogoPainted;

  void _completeFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => onLogoPainted());

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      systemNavigationBarColor: JmcColors.navy,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
    child: Scaffold(
      backgroundColor: JmcColors.navy,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: LayoutBuilder(
            builder: (context, constraints) => CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      Image.asset(
                        jmcLogoAsset,
                        width: constraints.maxWidth.clamp(0, 280).toDouble(),
                        semanticLabel: 'JMC Study Hub',
                        frameBuilder: (_, child, frame, _) {
                          if (frame != null) _completeFrame();
                          return child;
                        },
                        errorBuilder: (_, _, _) {
                          _completeFrame();
                          return const SizedBox.shrink();
                        },
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'लक्ष्य आपका साथ हमारा',
                        textAlign: TextAlign.center,
                        locale: const Locale('hi'),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: JmcColors.white,
                          fontWeight: FontWeight.w500,
                          fontFamilyFallback: const [
                            'Noto Sans Devanagari',
                            'Noto Sans',
                          ],
                        ),
                      ),
                      const Spacer(flex: 2),
                      const SizedBox(
                        width: 96,
                        height: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: JmcColors.yellow,
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: const Text(
                          'Getting things ready…',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: JmcColors.white),
                        ),
                      ),
                      const Spacer(flex: 2),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
