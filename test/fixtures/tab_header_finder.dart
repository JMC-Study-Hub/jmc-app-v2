import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/shared/jmc_logo.dart';

Finder findTabHeader(String destination) => find.byWidgetPredicate(
  (widget) => widget is JmcTabHeader && widget.destination == destination,
  description: 'branded $destination tab header',
);
