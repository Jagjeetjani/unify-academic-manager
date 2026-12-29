import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../timetable/timetable_helpers.dart';
import 'mess_menu_models.dart';
import 'mess_pass_helpers.dart';

/// Opens the Apple iOS 26 Weekly Mess Menu modal bottom sheet.
Future<void> showWeeklyMessMenuSheet(BuildContext context) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const WeeklyMessMenuSheet(),
  );
}

/// Reusable unified vs. Boys/Girls split dish display shared across Home,
/// Mess QR sheet, and Weekly Mess Menu sheet.
/// When [preferredStayMode] is `'boys'` or `'girls'`, that row renders first
/// with a crisp `Your Mess` tag while keeping BOTH menus visible.
class MessMenuDishLines extends StatelessWidget {
  const MessMenuDishLines({
    super.key,
    required this.item,
    this.unifiedMaxLines,
    this.fontSize = 13,
    this.textColor,
    this.preferredStayMode = '',
  });

  final MealMenuItem item;
  /// `null` allows full multi-line wrapping with zero ellipsis truncation.
  final int? unifiedMaxLines;
  final double fontSize;
  final Color? textColor;
  final String preferredStayMode;

  @override
  Widget build(BuildContext context) {
    final fg = textColor ?? CuPalette.secondaryLabel(context);
    if (!item.isSplit) {
      return Text(
        item.singleLineSummary,
        maxLines: unifiedMaxLines,
        overflow: unifiedMaxLines == null
            ? TextOverflow.visible
            : TextOverflow.ellipsis,
        softWrap: true,
        style: TextStyle(
          fontSize: fontSize,
          height: 1.32,
          fontWeight: FontWeight.w500,
          color: fg,
        ),
      );
    }

    final boysRow = _SplitDishRow(
      tag: 'Boys',
      tagColor: CuPalette.blue(context),
      dish: item.boys!.trim(),
      fontSize: fontSize - 0.5,
      textColor: fg,
      isPreferred: preferredStayMode == 'boys',
    );
    final girlsRow = _SplitDishRow(
      tag: 'Girls',
      tagColor: CuPalette.purple(context),
      dish: item.girls!.trim(),
      fontSize: fontSize - 0.5,
      textColor: fg,
      isPreferred: preferredStayMode == 'girls',
    );
    final girlsFirst = preferredStayMode == 'girls';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        girlsFirst ? girlsRow : boysRow,
        const SizedBox(height: 8),
        girlsFirst ? boysRow : girlsRow,
      ],
    );
  }
}

class _SplitDishRow extends StatelessWidget {
  const _SplitDishRow({
    required this.tag,
    required this.tagColor,
    required this.dish,
    required this.fontSize,
    required this.textColor,
    this.isPreferred = false,
  });

  final String tag;
  final Color tagColor;
  final String dish;
  final double fontSize;
  final Color textColor;
  final bool isPreferred;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 5,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              constraints: const BoxConstraints(minWidth: 38),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: tagColor.withValues(alpha: isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                tag,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: tagColor,
                  letterSpacing: 0.1,
                ),
              ),
            ),
            if (isPreferred)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: CuPalette.green(context)
                      .withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'Your Mess',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.green(context),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 3.5),
        Text(
          dish,
          softWrap: true,
          style: TextStyle(
            fontSize: fontSize,
            height: 1.32,
            fontWeight: isPreferred ? FontWeight.w600 : FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _MealMeta {
  const _MealMeta({
    required this.key,
    required this.label,
    required this.startMin,
    required this.endMin,
    required this.icon,
  });

  final String key;
  final String label;
  final int startMin;
  final int endMin;
  final IconData icon;
}

const _mealMetas = <_MealMeta>[
  _MealMeta(
    key: 'breakfast',
    label: 'Breakfast',
    startMin: 450,
    endMin: 570,
    icon: Icons.wb_twilight_rounded,
  ),
  _MealMeta(
    key: 'lunch',
    label: 'Lunch',
    startMin: 720,
    endMin: 870,
    icon: Icons.wb_sunny_rounded,
  ),
  _MealMeta(
    key: 'snacks',
    label: 'Snacks',
    startMin: 990,
    endMin: 1080,
    icon: Icons.coffee_rounded,
  ),
  _MealMeta(
    key: 'dinner',
    label: 'Dinner',
    startMin: 1170,
    endMin: 1290,
    icon: Icons.nights_stay_rounded,
  ),
];

class WeeklyMessMenuSheet extends ConsumerStatefulWidget {
  const WeeklyMessMenuSheet({super.key});

  @override
  ConsumerState<WeeklyMessMenuSheet> createState() =>
      _WeeklyMessMenuSheetState();
}

class _WeeklyMessMenuSheetState extends ConsumerState<WeeklyMessMenuSheet> {
  static const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  late int _selectedIndex;
  int _dayDirection = 1;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _selectedIndex = (DateTime.now().weekday - 1).clamp(0, 6);
    if (ref.read(appControllerProvider).messMenu == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(appControllerProvider.notifier).refreshMessMenu();
        }
      });
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    HapticFeedback.selectionClick();
    setState(() => _refreshing = true);
    await ref
        .read(appControllerProvider.notifier)
        .refreshMessMenu(forceRefresh: true);
    if (mounted) setState(() => _refreshing = false);
  }

  String _timingLabel(
    _MealMeta meta,
    WeeklyMessMenu? menu,
    int weekdayIndex, {
    required bool use24Hour,
  }) {
    final override = menu?.timingForDay(meta.key, weekdayIndex);
    final sMin = override?.startMinutes ?? meta.startMin;
    final eMin = override?.endMinutes ?? meta.endMin;
    final start = formatClassTime(
      '$sMin',
      use24Hour: use24Hour,
      includePeriod: use24Hour || (sMin ~/ 60 >= 12) != (eMin ~/ 60 >= 12),
    );
    final end = formatClassTime('$eMin', use24Hour: use24Hour);
    return '$start – $end';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final menu = state.messMenu;
    final use24 = state.preferences.use24HourTime;
    final isDark = CuPalette.isDark(context);
    final now = DateTime.now();
    final todayIdx = (now.weekday - 1).clamp(0, 6);
    final mealWindow = resolveActiveMealWindow(
      now,
      use24Hour: use24,
      messMenu: menu,
    );
    final dayKey = WeeklyMessMenu.weekdayKeys[_selectedIndex];
    final dayMenu = menu?.dayForKey(dayKey);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final subtitle = (menu != null && menu.weekOf.isNotEmpty)
        ? formatFriendlyWeekOf(menu.weekOf)
        : 'Weekly Hostel Menu';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: BoxDecoration(
        color: isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: isDark ? CuPalette.cardBorder(context) : Colors.transparent,
          width: 0.6,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 38,
                    height: 4.5,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),

                // Header
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mess Menu',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: CuPalette.label(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CuAnimatedRefreshButton(
                      tooltip: 'Force refresh menu',
                      size: 20,
                      isLoading: _refreshing,
                      onPressed: _refreshing ? null : _refresh,
                    ),
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: CuPalette.secondaryFill(context),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (menu != null && menu.notice.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: CuPalette.orange(context)
                          .withValues(alpha: isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.campaign_rounded,
                          size: 16,
                          color: CuPalette.orange(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            menu.notice,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: CuPalette.orange(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // 7-day pill strip (Mon–Sun) with sliding active thumb
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: CuPalette.secondaryFill(context),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Stack(
                    children: [
                      AnimatedAlign(
                        alignment: Alignment(
                          -1.0 + (2.0 * _selectedIndex / (_shortDays.length - 1)),
                          0,
                        ),
                        duration: isReducedMotion(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        child: FractionallySizedBox(
                          widthFactor: 1 / _shortDays.length,
                          child: Container(
                            height: 40,
                            decoration: BoxDecoration(
                              color: CuPalette.blue(context),
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < _shortDays.length; i++)
                            Expanded(
                              child: _MenuDayPill(
                                label: _shortDays[i],
                                selected: i == _selectedIndex,
                                isToday: i == todayIdx,
                                onTap: () {
                                  if (_selectedIndex != i) {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _dayDirection = i > _selectedIndex ? 1 : -1;
                                      _selectedIndex = i;
                                    });
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),

          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 22 + bottomInset),
              child: CuDirectionalSwitch(
                direction: _dayDirection,
                child: KeyedSubtree(
                  key: ValueKey('menu-day-$dayKey'),
                  child: dayMenu == null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              menu == null
                                  ? 'Menu loading — tap refresh to try again.'
                                  : 'No menu listed for this day.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ),
                          ),
                        )
                      : CuInsetGroupedList(
                          dividerIndent: 52,
                          children: [
                            for (final meta in _mealMetas)
                              _MealMenuRow(
                                meta: meta,
                                timing: _timingLabel(
                                  meta,
                                  menu,
                                  _selectedIndex,
                                  use24Hour: use24,
                                ),
                                item: dayMenu.mealByKey(meta.key),
                                isActive: _selectedIndex == todayIdx &&
                                    mealWindow.isActive &&
                                    mealWindow.mealName.toLowerCase() == meta.key,
                                preferredStayMode: state.preferences.stayMode,
                              ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuDayPill extends StatelessWidget {
  const _MenuDayPill({
    required this.label,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    final fg = selected ? Colors.white : CuPalette.label(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 40,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedDefaultTextStyle(
                duration: isReducedMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
                child: Text(label, maxLines: 1),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: isToday
                    ? (selected ? Colors.white : blue)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MealMenuRow extends StatelessWidget {
  const _MealMenuRow({
    required this.meta,
    required this.timing,
    required this.item,
    required this.isActive,
    this.preferredStayMode = '',
  });

  final _MealMeta meta;
  final String timing;
  final MealMenuItem item;
  final bool isActive;
  final String preferredStayMode;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final orange = CuPalette.orange(context);
    final badgeColor = isActive ? orange : CuPalette.secondaryLabel(context);

    return Container(
      color: isActive
          ? orange.withValues(alpha: isDark ? 0.10 : 0.06)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(meta.icon, size: 16, color: badgeColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      meta.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: isActive ? orange : CuPalette.label(context),
                      ),
                    ),
                    if (isActive)
                      StatusPill(label: 'Live', color: orange),
                  ],
                ),
                const SizedBox(height: 1.5),
                Text(
                  timing,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                if (item.isEmpty)
                  Text(
                    'Not listed',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: CuPalette.tertiaryLabel(context),
                    ),
                  )
                else
                  MessMenuDishLines(
                    item: item,
                    unifiedMaxLines: null,
                    fontSize: 13.5,
                    textColor: CuPalette.label(context),
                    preferredStayMode: preferredStayMode,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
