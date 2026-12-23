// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const jmcLogoAsset = 'assets/brand/jmc-logo-on-navy.png';

/// The official artwork on light surfaces, with only the wordmark recolored.
class JmcLightLogo extends StatelessWidget {
  const JmcLightLogo({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    const artwork = Image(
      image: AssetImage(jmcLogoAsset),
      fit: BoxFit.fill,
      excludeFromSemantics: true,
    );
    return Semantics(
      image: true,
      label: 'JMC Study Hub',
      child: SizedBox(
        width: height * 483 / 262,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(clipper: const _JmcLogoClip(blocks: true), child: artwork),
            ClipPath(
              clipper: const _JmcLogoClip(blocks: false),
              child: const ColorFiltered(
                colorFilter: ColorFilter.mode(Colors.black, BlendMode.srcIn),
                child: artwork,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JmcLogoClip extends CustomClipper<Path> {
  const _JmcLogoClip({required this.blocks});
  final bool blocks;

  @override
  Path getClip(Size size) {
    // Coordinate boundaries of the three blocks in the 483 × 262 source.
    final shape = Path()
      ..addRect(
        Rect.fromLTWH(0, 0, size.width * 115 / 483, size.height * 113 / 262),
      )
      ..addRect(
        Rect.fromLTWH(
          0,
          size.height * 113 / 262,
          size.width * 234 / 483,
          size.height * 122 / 262,
        ),
      );
    return blocks
        ? shape
        : Path.combine(
            PathOperation.difference,
            Path()..addRect(Offset.zero & size),
            shape,
          );
  }

  @override
  bool shouldReclip(_JmcLogoClip oldClipper) => blocks != oldClipper.blocks;
}

class JmcTabHeader extends StatelessWidget implements PreferredSizeWidget {
  const JmcTabHeader({super.key, required this.destination, this.actions});

  final String destination;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => JmcPageHeader(
    title: destination,
    showLogo: true,
    showBack: false,
    actions: actions,
  );
}

class JmcPageHeader extends StatelessWidget implements PreferredSizeWidget {
  const JmcPageHeader({
    super.key,
    required this.title,
    this.showLogo = false,
    this.showBack = true,
    this.actions,
  });

  final String title;
  final bool showLogo, showBack;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: showBack,
    centerTitle: false,
    title: Row(
      children: [
        if (showLogo) ...[
          Image.asset(
            jmcLogoAsset,
            height: 26,
            width: 48,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 10),
        ],
        Flexible(
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
    actions: actions,
  );
}

class JmcAccountAvatar extends StatelessWidget {
  const JmcAccountAvatar({super.key, this.name, this.radius = 22});

  final String? name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final words = name?.trim().split(RegExp(r'\s+')) ?? const <String>[];
    final initials = words
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: colors.primaryContainer,
        foregroundColor: colors.onPrimaryContainer,
        child: initials.isEmpty
            ? const Icon(Icons.person_outline)
            : Text(initials),
      ),
    );
  }
}

class JmcReveal extends StatelessWidget {
  const JmcReveal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.88, end: 1),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: child,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
        );
}

class JmcProfileMenu extends StatelessWidget {
  const JmcProfileMenu({
    super.key,
    this.onSignIn,
    this.onSignUp,
    this.onProfile,
    this.onSettings,
    this.onSignOut,
    this.onSupport,
    this.name,
  });

  final VoidCallback? onSignIn;
  final VoidCallback? onSignUp;
  final VoidCallback? onProfile;
  final VoidCallback? onSettings;
  final VoidCallback? onSignOut;
  final VoidCallback? onSupport;
  final String? name;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Profile menu',
    icon: JmcAccountAvatar(name: name, radius: 16),
    style: const ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(48)),
      visualDensity: VisualDensity.standard,
    ),
    position: PopupMenuPosition.under,
    color: Theme.of(context).colorScheme.surface,
    shadowColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    onSelected: (action) => action(),
    itemBuilder: (context) => [
      if (name case final verifiedName?)
        PopupMenuItem(
          enabled: false,
          child: Text(
            verifiedName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      for (final (label, icon, action) in [
        ('Sign in', Icons.login, onSignIn),
        ('Sign up', Icons.person_add_outlined, onSignUp),
        ('Open Profile', Icons.person_outline, onProfile),
        ('Account Settings', Icons.settings_outlined, onSettings),
        ('Sign out', Icons.logout, onSignOut),
        ('Help and Support', Icons.help_outline, onSupport),
      ])
        if (action != null)
          PopupMenuItem(
            value: action,
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Flexible(child: Text(label)),
              ],
            ),
          ),
    ],
  );
}
