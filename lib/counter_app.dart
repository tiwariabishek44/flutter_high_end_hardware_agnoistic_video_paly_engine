import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/*
  HOW TO RUN THIS:
  1. Open this file in your IDE.
  2. Press F5 (or your Run button).
  3. This is a standalone demo of Riverpod's modern Notifier pattern.
*/

// --- 1. THE LOGIC (Notifier) ---
// This class holds our data (the number) and our functions (increment).
class Counter extends Notifier<int> {
  @override
  int build() => 0; // The starting value

  void increment() {
    state++; // 'state' is the current value of the counter
  }
}

// --- 2. THE PROVIDER ---
// This global constant allows any widget in your app to access our Counter.
final counterProvider = NotifierProvider<Counter, int>(Counter.new);

void main() {
  runApp(
    // --- 3. THE SCOPE ---
    // Every Riverpod app MUST be wrapped in ProviderScope.
    const ProviderScope(child: CounterApp()),
  );
}

class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      home: const CounterScreen(),
    );
  }
}

// --- 4. THE WIDGET (ConsumerWidget) ---
// Instead of StatelessWidget, we use ConsumerWidget to get access to 'ref'.
class CounterScreen extends ConsumerWidget {
  const CounterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // --- 5. WATCHING THE STATE ---
    // 'ref.watch' listens for changes. If the counter changes, this widget rebuilds!
    final count = ref.watch(counterProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riverpod Crash Course'),
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('You have pushed the button this many times:'),
            Text(
              '$count',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        // --- 6. READING FOR ACTIONS ---
        // Use 'ref.read' for clicks/actions so you don't rebuild while sitting there.
        onPressed: () => ref.read(counterProvider.notifier).increment(),
        tooltip: 'Increment',
        child: const Icon(Icons.add),
      ),
    );
  }
}
