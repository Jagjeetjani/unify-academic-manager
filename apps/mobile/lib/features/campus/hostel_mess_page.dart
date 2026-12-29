import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../mess/mess_menu_models.dart';
import '../mess/weekly_mess_menu_sheet.dart';
import 'campus_shared.dart';

class HostelMessPage extends ConsumerWidget {
  const HostelMessPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final hostel = state.snapshot?.hostel;
    final liveMenu = state.messMenu;
    final fallbackMenu = state.bundle?.messMenu ?? const [];
    final weekdayKeys = WeeklyMessMenu.weekdayKeys;
    final todayIdx = (DateTime.now().weekday - 1).clamp(0, 6);
    final todayKey = const [
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ][todayIdx];
    final todayLiveKey = weekdayKeys[todayIdx];
    final dayLabels = const {
      'monday': 'Mon',
      'tuesday': 'Tue',
      'wednesday': 'Wed',
      'thursday': 'Thu',
      'friday': 'Fri',
      'saturday': 'Sat',
      'sunday': 'Sun',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Hostel & Mess Menu')),
      body: LazySection(
        section: 'hostel',
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!prefs.isDayScholar) ...[
              SurfaceCard(
                color: CuPalette.warning.withValues(alpha: 0.12),
                borderColor: CuPalette.warning.withValues(alpha: 0.35),
                onTap: () => context.push('/mess-barcode'),
                child: const Row(
                  children: [
                    Icon(
                      Icons.qr_code_2_rounded,
                      color: CuPalette.warning,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live Mess Meal Code',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'Auto-refreshing high-contrast barcode',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios_rounded, size: 14),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (hostel != null && hostel.isAllocated)
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hostel.hostelName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (hostel.roomNo.isNotEmpty) 'Room ${hostel.roomNo}',
                        if (hostel.seaterType.isNotEmpty) hostel.seaterType,
                        if (hostel.block.isNotEmpty) hostel.block,
                      ].join(' • '),
                    ),
                    if (hostel.messName.isNotEmpty)
                      Text('Mess: ${hostel.messName}'),
                    if (hostel.messTimings.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        hostel.messTimings,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (hostel.wardenName.isNotEmpty) ...[
                      const Divider(height: 20),
                      Row(
                        children: [
                          Expanded(child: Text('Warden: ${hostel.wardenName}')),
                          if (hostel.wardenPhone.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => openCampusExternal(
                                context,
                                'tel:${hostel.wardenPhone}',
                              ),
                              icon: const Icon(Icons.call_outlined, size: 16),
                              label: const Text('Call'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              )
            else
              const SurfaceCard(
                child: Text('Day scholar / no hostel allocation found.'),
              ),
            SectionHeader(
              title: 'Weekly Mess Menu',
              trailing: Text(
                (liveMenu != null && liveMenu.weekOf.isNotEmpty)
                    ? formatFriendlyWeekOf(liveMenu.weekOf)
                    : (state.bundle?.messMenuLabel ?? ''),
                style: const TextStyle(fontSize: 11),
              ),
            ),
            if (liveMenu != null && liveMenu.isValid)
              ...weekdayKeys.map((key) {
                final dayMenu = liveMenu.dayForKey(key);
                if (dayMenu == null) return const SizedBox.shrink();
                final isToday = key == todayLiveKey;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SurfaceCard(
                    borderColor: isToday ? CuPalette.warning : null,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              dayLabels[key] ?? key,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            if (isToday) ...[
                              const SizedBox(width: 8),
                              const StatusPill(
                                label: 'TODAY',
                                color: CuPalette.warning,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final pair in [
                          ('Breakfast', dayMenu.breakfast),
                          ('Lunch', dayMenu.lunch),
                          ('Snacks', dayMenu.snacks),
                          ('Dinner', dayMenu.dinner),
                        ])
                          if (pair.$2.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      pair.$1,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: MessMenuDishLines(
                                      item: pair.$2,
                                      fontSize: 12.5,
                                      preferredStayMode: prefs.stayMode,
                                      textColor: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                );
              })
            else
              ...fallbackMenu.map((m) {
                final isToday = m.dayOfWeek == todayKey;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SurfaceCard(
                    borderColor: isToday ? CuPalette.warning : null,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              m.dayOfWeek,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            if (isToday) ...[
                              const SizedBox(width: 8),
                              const StatusPill(
                                label: 'TODAY',
                                color: CuPalette.warning,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        _MealLine('Breakfast', m.breakfast),
                        _MealLine('Lunch', m.lunch),
                        _MealLine('Snacks', m.snacks),
                        _MealLine('Dinner', m.dinner),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _MealLine extends StatelessWidget {
  const _MealLine(this.meal, this.items);
  final String meal;
  final String items;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 72,
              child: Text(
                meal,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
            Expanded(
              child: Text(
                items,
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
}
