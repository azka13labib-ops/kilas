import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app.dart';
import 'data/sync_worker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  try {
    await SyncWorker.initialize();
  } catch (_) {
    // Non-Android / preview fallback without crashing app launch.
  }
  runApp(
    const ProviderScope(
      child: SelaApp(),
    ),
  );
}
