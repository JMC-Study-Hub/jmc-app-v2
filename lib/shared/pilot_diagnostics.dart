import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

const richPilotDiagnostics =
    kDebugMode && bool.fromEnvironment('JMC_AUTH_PILOT_INSTALL');

Stopwatch? pilotTimer() => richPilotDiagnostics ? (Stopwatch()..start()) : null;

void pilotStructure({
  required int tables,
  required int merged,
  required int images,
  required bool hindi,
  required bool english,
}) {
  if (richPilotDiagnostics)
    debugPrint(
      'JMC_RICH_PILOT reader.structure '
      'tables=$tables merged=$merged images=$images hindi=$hindi english=$english',
    );
}

void pilotResult(Stopwatch? timer, String event, {int? status}) {
  if (timer == null) return;
  debugPrint(
    'JMC_RICH_PILOT $event ms=${timer.elapsedMilliseconds}'
    '${status == null ? '' : ' status=$status'}',
  );
}

void pilotFrame(Stopwatch? timer, String event, {bool Function()? valid}) {
  if (timer == null) return;
  SchedulerBinding.instance.addPostFrameCallback((_) {
    if (valid?.call() ?? true) pilotResult(timer, event);
  });
}
