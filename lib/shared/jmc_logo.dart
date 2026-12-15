// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const jmcLogoAsset = 'assets/brand/jmc-logo-on-navy.png';

class JmcTabHeader extends StatelessWidget implements PreferredSizeWidget {
  const JmcTabHeader({super.key, required this.destination, this.actions});

  final String destination;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    centerTitle: false,
    title: Semantics(
      label: destination,
      child: Image.asset(
        jmcLogoAsset,
        height: 44,
        fit: BoxFit.contain,
        semanticLabel: 'JMC Study Hub',
      ),
    ),
    actions: actions,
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
  });

  final VoidCallback? onSignIn;
  final VoidCallback? onSignUp;
  final VoidCallback? onProfile;
  final VoidCallback? onSettings;
  final VoidCallback? onSignOut;
  final VoidCallback? onSupport;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Profile menu',
    icon: const Icon(Icons.person_outline),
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
