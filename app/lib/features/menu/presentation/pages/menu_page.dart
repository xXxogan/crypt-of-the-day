import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../l10n/l10n.dart';

@RoutePage()
class MenuPage extends StatelessWidget {
  const MenuPage({super.key});

  // Слайс: seed захардкожен, DayRepository появится отдельной задачей.
  static const _sliceSeed = 0x1F2E3D4C;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: .min,
            children: [
              Text(l10n.appTitle, style: text.headlineMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
              const SizedBox(height: 24),
              Text(l10n.menuFontCheck, style: text.bodyLarge),
              const SizedBox(height: 32),
              FilledButton(
                onPressed: () => context.router.push(GameRoute(daySeed: _sliceSeed)),
                child: Text(l10n.menuStart),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
