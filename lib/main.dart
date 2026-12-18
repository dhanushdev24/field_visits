import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'data/photo_storage.dart';
import 'data/visit_api.dart';
import 'data/visit_store.dart';
import 'screens/visits_screen.dart';
import 'visits_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PhotoStorage.init();
  final store = await SqliteVisitStore.open();

  // Local stub endpoint. Swap for HttpVisitApi(Uri.parse('https://...'))
  // when there is a real backend.
  // The demo "signal" switch is remembered, so you can go offline, log a
  // visit, kill the app, and see it still waiting after a restart.
  // Written with flush so it survives the app being killed right after.
  final docs = await getApplicationDocumentsDirectory();
  final flag = File(p.join(docs.path, 'sim_offline'));
  final api = FakeVisitApi(failureRate: 0.3, online: !flag.existsSync());

  final controller = VisitsController(
    store: store,
    api: api,
    onSimulatedOnlineChanged: (online) => online
        ? (flag.existsSync() ? flag.deleteSync() : null)
        : flag.writeAsStringSync('1', flush: true),
  );
  await controller.start();
  runApp(FieldVisitsApp(controller: controller));
}

class FieldVisitsApp extends StatefulWidget {
  const FieldVisitsApp({super.key, required this.controller});
  final VisitsController controller;

  @override
  State<FieldVisitsApp> createState() => _FieldVisitsAppState();
}

class _FieldVisitsAppState extends State<FieldVisitsApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the foreground: the day may have changed, and the network
    // may be back. Refresh and try right away.
    if (state == AppLifecycleState.resumed) {
      PhotoStorage.init().then((_) => widget.controller.refresh());
      widget.controller.sync.syncNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F6F5C),
        useMaterial3: true,
      ),
      home: VisitsScreen(controller: widget.controller),
    );
  }
}
