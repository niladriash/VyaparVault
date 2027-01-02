import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';

/// Welcome banner shown on the Home Dashboard before any company exists.
class HomeEmptyWelcomeCard extends StatelessWidget {
  /// Creates a [HomeEmptyWelcomeCard].
  const HomeEmptyWelcomeCard({required this.onAddCompany, super.key});

  /// Callback invoked when the user taps **Add First Company**.
  final VoidCallback onAddCompany;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Image.asset('assets/icon/app_icon.png', width: 52, height: 52),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Welcome to ${AppBrand.name}',
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppBrand.tagline,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Get started by creating your first seller company profile.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAddCompany,
              icon: const Icon(Icons.business_outlined),
              label: const Text('Add First Company'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Summary KPI tile displayed on the Home Dashboard overview grid.
class HomeKpiCard extends StatelessWidget {
  /// Creates a [HomeKpiCard].
  const HomeKpiCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
    super.key,
  });

  /// Fixed card width computed by the dashboard layout.
  final double width;

  /// Leading accent icon.
  final IconData icon;

  /// Upper metric title.
  final String label;

  /// Formatted headline value.
  final String value;

  /// Secondary descriptor below [value].
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(icon, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: theme.textTheme.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
