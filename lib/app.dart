import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/capture/capture_screen.dart';
import 'features/library/library_screen.dart';
import 'features/settings/settings_screen.dart';
import 'providers/app_providers.dart';
import 'services/native_audio_bridge.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

class SelaApp extends ConsumerStatefulWidget {
  const SelaApp({super.key});

  @override
  ConsumerState<SelaApp> createState() => _SelaAppState();
}

class _SelaAppState extends ConsumerState<SelaApp> with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeAudioBridge.instance.setUiForeground(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeAudioBridge.instance.setUiForeground(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    NativeAudioBridge.instance.setUiForeground(isForeground);

    if (isForeground) {
      ref.read(permissionsProvider.notifier).refresh();
      ref.read(engineStatusProvider.notifier).refresh();
      ref.read(clipsProvider.notifier).reload();
    } else {
      ref.read(engineStatusProvider.notifier).clearAmplitude();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'Kilas',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themePreference.mode,
      home: _MainShell(
        currentIndex: _tabIndex,
        onTabChanged: (idx) {
          setState(() => _tabIndex = idx);
          if (idx == 1) {
            ref.read(clipsProvider.notifier).reload();
          }
        },
      ),
    );
  }
}

class _MainShell extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabChanged;

  const _MainShell({
    required this.currentIndex,
    required this.onTabChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      body: IndexedStack(
        index: currentIndex,
        children: const <Widget>[
          CaptureScreen(),
          LibraryScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.background,
          border: Border(top: BorderSide(color: p.border, width: 1)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: p.background,
            indicatorColor: Colors.transparent,
            elevation: 0,
            height: 64,
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                color: selected ? p.interactivePrimary : p.textMuted,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              );
            }),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                color: selected ? p.interactivePrimary : p.textMuted,
                size: 22,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: onTabChanged,
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.mic_none_outlined),
                selectedIcon: Icon(Icons.mic_outlined),
                label: 'Rekam',
              ),
              NavigationDestination(
                icon: Icon(Icons.graphic_eq_outlined),
                selectedIcon: Icon(Icons.graphic_eq),
                label: 'Klip',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Setelan',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
