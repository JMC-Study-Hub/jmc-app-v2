// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class JmcAppearance extends StatefulWidget {
  const JmcAppearance({super.key, required this.builder});
  final Widget Function(BuildContext, ThemeMode) builder;

  @override
  State<JmcAppearance> createState() => _AppearanceState();
}

class _AppearanceState extends State<JmcAppearance> {
  static const _channel = MethodChannel('jmc/secure_session');
  ThemeMode mode = ThemeMode.system;
  Future<void> _writes = Future.value();
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final revision = _revision;
    try {
      final stored = await _channel.invokeMethod<String>('appearanceRead');
      if (mounted && revision == _revision) {
        setState(
          () => mode =
              ThemeMode.values
                  .where((value) => value.name == stored)
                  .firstOrNull ??
              ThemeMode.system,
        );
      }
    } on PlatformException {
      // System appearance remains usable if local storage is unavailable.
    } on MissingPluginException {
      // Theme switching still works for the current session.
    }
  }

  Future<void> choose(ThemeMode value) async {
    setState(() {
      mode = value;
      _revision++;
    });
    final write = _writes.then(
      (_) =>
          _channel.invokeMethod<void>('appearanceWrite', {'mode': value.name}),
    );
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await write;
  }

  @override
  Widget build(BuildContext context) => _AppearanceScope(
    state: this,
    mode: mode,
    child: widget.builder(context, mode),
  );
}

class _AppearanceScope extends InheritedWidget {
  const _AppearanceScope({
    required this.state,
    required this.mode,
    required super.child,
  });
  final _AppearanceState state;
  final ThemeMode mode;

  @override
  bool updateShouldNotify(_AppearanceScope oldWidget) => mode != oldWidget.mode;
}

class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = context
        .dependOnInheritedWidgetOfExactType<_AppearanceScope>()
        ?.state;
    if (appearance == null) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.brightness_6_outlined),
      title: const Text('Appearance'),
      trailing: DropdownButton<ThemeMode>(
        value: appearance.mode,
        items: const [
          DropdownMenuItem(
            value: ThemeMode.system,
            child: Text('System default'),
          ),
          DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
          DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
        ],
        onChanged: (value) async {
          if (value == null) return;
          try {
            await appearance.choose(value);
          } on PlatformException {
            if (context.mounted)
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Appearance could not be saved.')),
              );
          } on MissingPluginException {
            // Current-session appearance is available without persistence.
          }
        },
      ),
    );
  }
}
