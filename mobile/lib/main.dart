import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app.dart';

import 'features/settings/presentation/personalization.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final display = await DisplayPreferences.load();
  runApp(
    ProviderScope(
      overrides: [initialDisplay.overrideWithValue(display)],
      child: const Spendwise(),
    ),
  );
}
