import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'features/basic_mode/screens/basic_mode_screen.dart';
import 'features/my_works/screens/my_works_screen.dart';

class SonicForgeApp extends StatelessWidget {
  const SonicForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SonicForge',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkStudioTheme(),
      home: const WorkspaceShell(),
    );
  }
}

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({super.key});

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  int _index = 0;
  final _basicKey = GlobalKey<BasicModeScreenState>();

  Future<void> _openWorkInBasicMode(String filePath) async {
    setState(() => _index = 0);
    await _basicKey.currentState?.loadExternalAudioPath(filePath);
  }

  @override
  Widget build(BuildContext context) {
    final screens = <Widget>[
      BasicModeScreen(key: _basicKey),
      const _PhasePlaceholder(
        title: 'Multi-Track Studio',
        subtitle: 'Planned for Phase 4',
      ),
      MyWorksScreen(onOpenInBasicMode: _openWorkInBasicMode),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.bolt_outlined),
            selectedIcon: Icon(Icons.bolt),
            label: 'Basic',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_special_outlined),
            selectedIcon: Icon(Icons.folder_special),
            label: 'My Works',
          ),
          NavigationDestination(
            icon: Icon(Icons.graphic_eq_outlined),
            selectedIcon: Icon(Icons.graphic_eq),
            label: 'Studio',
          ),
        ],
      ),
    );
  }
}

class _PhasePlaceholder extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PhasePlaceholder({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Text(
          '$title — $subtitle',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}