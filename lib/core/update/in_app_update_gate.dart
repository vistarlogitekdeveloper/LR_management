import 'package:flutter/material.dart';

import 'in_app_update_controller.dart';

/// Wraps the whole app (via `MaterialApp.router(builder: ...)`) and runs the
/// Google Play flexible-update check once after the first frame.
///
/// When an accepted update has finished downloading, it shows a snack bar
/// with a "Restart" action through [messengerKey]. On web, iOS and debug
/// builds the controller does nothing, so this widget is just [child].
class InAppUpdateGate extends StatefulWidget {
  const InAppUpdateGate({
    required this.messengerKey,
    required this.child,
    this.controllerFactory,
    super.key,
  });

  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  /// Tests inject a controller with a fake Play API; the app uses the default.
  final InAppUpdateController Function(VoidCallback onReadyToInstall)?
  controllerFactory;

  @override
  State<InAppUpdateGate> createState() => _InAppUpdateGateState();
}

class _InAppUpdateGateState extends State<InAppUpdateGate>
    with WidgetsBindingObserver {
  late final InAppUpdateController _controller;

  @override
  void initState() {
    super.initState();
    final factory =
        widget.controllerFactory ??
        (onReady) => InAppUpdateController(onReadyToInstall: onReady);
    _controller = factory(_showRestartPrompt);
    WidgetsBinding.instance.addObserver(this);
    // After the first frame so Play's dialog never competes with startup.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _controller.checkOnLaunch(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.checkOnResume();
  }

  void _showRestartPrompt() {
    widget.messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: const Text('A new version of VTMS is ready.'),
        // Long enough to notice. If ignored, it is offered again on the next
        // launch, because Play keeps the downloaded update until installed.
        duration: const Duration(seconds: 30),
        action: SnackBarAction(
          label: 'RESTART',
          onPressed: _controller.installNow,
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
