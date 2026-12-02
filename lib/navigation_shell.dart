// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum _Destination {
  home('Home', Icons.home_outlined),
  courses('Courses', Icons.menu_book_outlined),
  tests('Tests', Icons.assignment_outlined),
  myLearning('My Learning', Icons.school_outlined),
  account('Account', Icons.person_outline);

  const _Destination(this.label, this.icon);

  final String label;
  final IconData icon;
}

class NavigationShell extends StatefulWidget {
  const NavigationShell({super.key, required this.catalogue});

  final Widget catalogue;

  @override
  State<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends State<NavigationShell> {
  _Destination _selected = _Destination.home;
  bool _openedCourses = false;

  void _select(_Destination destination) {
    if (destination == _selected) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _selected = destination;
      if (destination == _Destination.courses) _openedCourses = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: IndexedStack(
        index: _selected.index,
        children: [
          for (final destination in _Destination.values)
            ExcludeFocus(
              excluding: destination != _selected,
              child: switch (destination) {
                _Destination.home => _LandingPage(
                  title: 'Home',
                  child: FilledButton(
                    onPressed: () => _select(_Destination.courses),
                    child: const Text('Browse courses'),
                  ),
                ),
                _Destination.courses =>
                  _openedCourses ? widget.catalogue : const SizedBox.shrink(),
                _Destination.tests => const _LandingPage(
                  title: 'Tests',
                  child: Text('Coming Soon'),
                ),
                _Destination.myLearning => const _LandingPage(
                  title: 'My Learning',
                  child: Text(
                    'Sign in to view your courses. Sign-in is coming soon.',
                  ),
                ),
                _Destination.account => const _LandingPage(
                  title: 'Account',
                  child: Text(
                    'Guest account. Account features are coming soon.',
                  ),
                ),
              },
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: colors.surface,
        indicatorColor: colors.secondaryContainer,
        selectedIndex: _selected.index,
        onDestinationSelected: (index) => _select(_Destination.values[index]),
        destinations: [
          for (final destination in _Destination.values)
            NavigationDestination(
              icon: Icon(destination.icon, color: colors.primary),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}

class _LandingPage extends StatelessWidget {
  const _LandingPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [child]),
    ),
  );
}
