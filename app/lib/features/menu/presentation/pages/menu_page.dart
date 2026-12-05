import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/di/injection.dart';
import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/network/daily_api.dart';
import '../../../../core/network/local_attempts.dart';
import '../../../../l10n/l10n.dart';
import '../../../../l10n/locale_preference.dart';
import '../../data/models/day_seed.dart';
import '../cubit/menu_cubit.dart';
import '../cubit/menu_state.dart';
import '../widgets/daily_run_access.dart';

@RoutePage()
class MenuPage extends StatefulWidget {
  const MenuPage({super.key});

  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  static const _referenceRevealTaps = 5;
  int _titleTaps = 0;

  bool get _showReference => kDebugMode || _titleTaps >= _referenceRevealTaps;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final language = LocalePreferenceScope.maybeOf(context);
    return BlocProvider(
      create: (_) => getIt<MenuCubit>()..load(),
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -.24),
              radius: .85,
              colors: [AppColors.raised, AppColors.background],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: .min,
                  children: [
                    GestureDetector(
                      onTap: _showReference ? null : () => setState(() => _titleTaps++),
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.appTitle,
                          style: theme.textTheme.headlineLarge?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                          textAlign: .center,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 128),
                      child: BlocBuilder<MenuCubit, MenuState>(builder: _buildDay),
                    ),
                    if (language != null) ...[
                      const SizedBox(height: 24),
                      Semantics(
                        label: l10n.menuLanguage,
                        child: SegmentedButton<Locale>(
                          segments: const [
                            ButtonSegment(value: Locale('ru'), label: Text('Русский')),
                            ButtonSegment(value: Locale('en'), label: Text('English')),
                          ],
                          selected: {Localizations.localeOf(context)},
                          onSelectionChanged: (selection) => language.select(selection.single),
                        ),
                      ),
                    ],
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(onPressed: () => _openLegal('privacy.html'), child: Text(l10n.registrationPolicy)),
                        if (kIsWeb)
                          TextButton(onPressed: () => _openLegal('cookies.html'), child: Text(l10n.cookiePolicy)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLegal(String document) async {
    final base = kIsWeb ? Uri.base : Uri.https('crypt-of-the-day.duckdns.org');
    final uri = base.resolve('/legal/$document');
    try {
      if (await launchUrl(uri)) return;
    } on Exception {
      // Offer the address when the platform cannot open it.
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: SelectableText(uri.toString()),
        actions: [TextButton(onPressed: Navigator.of(context).pop, child: Text(context.l10n.graveClose))],
      ),
    );
  }

  Widget _buildDay(BuildContext context, MenuState state) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.bodyLarge;
    return Column(
      mainAxisSize: .min,
      children: switch (state) {
        MenuLoading() => [
          Semantics(
            liveRegion: true,
            child: Text(l10n.menuLoading, style: style, textAlign: .center),
          ),
        ],
        MenuReady(:final day) => _readyChildren(context, day),
        MenuReferenceChecked(:final day, :final expected, :final actual) => _referenceChildren(
          context,
          day,
          expected == actual
              ? l10n.menuReferenceOk(_hex(actual))
              : l10n.menuReferenceMismatch(_hex(expected), _hex(actual)),
        ),
        MenuReferenceFailed(:final day, :final name) => _referenceChildren(
          context,
          day,
          l10n.menuReferenceFailed(name),
        ),
        MenuFailure() => [
          Semantics(
            liveRegion: true,
            child: Text(l10n.menuError, style: style, textAlign: .center),
          ),
          const SizedBox(height: 32),
          FilledButton(onPressed: context.read<MenuCubit>().load, child: Text(l10n.menuRetry)),
        ],
      },
    );
  }

  List<Widget> _referenceChildren(BuildContext context, DaySeed day, String message) => [
    ..._readyChildren(context, day),
    const SizedBox(height: 8),
    Semantics(
      liveRegion: true,
      child: Text(message, style: Theme.of(context).textTheme.bodyLarge, textAlign: .center),
    ),
  ];

  List<Widget> _readyChildren(BuildContext context, DaySeed day) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final api = getIt.maybeGet<DailyApi>();
    final attempts = getIt.maybeGet<LocalAttempts>();
    return [
      Text(l10n.menuDate(day.date), style: theme.textTheme.bodyLarge, textAlign: .center),
      const SizedBox(height: 4),
      Text(
        l10n.menuSeed('0x${_hex(day.seed)}'),
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        textAlign: .center,
      ),
      const SizedBox(height: 32),
      if (api != null && attempts != null)
        DailyRunAccess(
          key: ValueKey(day.date),
          api: api,
          local: attempts,
          day: day,
          reloadDay: context.read<MenuCubit>().load,
          refreshDay: context.read<MenuCubit>().refreshDay,
        )
      else
        FilledButton(
          onPressed: () => context.router.push(GameRoute(daySeed: day.seed, dayDate: day.date)),
          child: Text(l10n.menuStart),
        ),
      if (_showReference) ...[
        const SizedBox(height: 8),
        TextButton(
          onPressed: context.read<MenuCubit>().checkReferenceRun,
          child: Text(l10n.menuReplayReference, textAlign: .center),
        ),
      ],
    ];
  }

  static String _hex(int value) => value.toRadixString(16).padLeft(8, '0').toUpperCase();
}
