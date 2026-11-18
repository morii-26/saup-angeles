import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/clock_provider.dart';
import 'providers/modal_guard_provider.dart';
import 'providers/session_provider.dart';
import 'widgets/common/floating_window.dart';
import 'views/auth/auth_gate.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';


void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  final container = ProviderContainer();

  // Loads this browser's saved date/time choice and starts syncing network
  // time, before the first screen reads the clock.
  container.read(clockProvider);

  // Single-session enforcement (signs this browser out when the same account
  // signs in elsewhere). Listened to from the root container, not from a
  // widget: Riverpod pauses subscriptions held by widgets that are covered
  // (a dialog or page on top), and a covered screen must still be signed out.
  container.listen<void>(sessionEnforcerProvider, (_, __) {});

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MyApp(),
    ),
  );
}


class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Saup Angeles',
      debugShowCheckedModeBanner: false,
      // Tracks open dialogs so background maps can lock their gestures.
      navigatorObservers: [
        ref.read(modalGuardObserverProvider),
        floatingWindowOrderObserver,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1A1A1A)),
        useMaterial3: true,
        fontFamily: 'Georgia',
      ),
      home: const AuthGate(),
    );
  }
}
