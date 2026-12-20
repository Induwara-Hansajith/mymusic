import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/region_service.dart';
import '../theme.dart';

Future<void> showRegionPickerSheet(
  BuildContext context, {
  required Color accent,
  required bool isLight,
}) async {
  final library = context.read<LibraryProvider>();
  final currentSetting = library.contentRegion;
  final detected = RegionService.resolveRegion('auto');

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: isLight ? Colors.white : const Color(0xFF141824),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final options = <(String setting, String title, String subtitle)>[
        (
          'auto',
          'Auto (device region)',
          'Currently ${detected.displayLabel}',
        ),
        for (final r in RegionService.presetRegions)
          (r.code, r.name, r.code == 'GLOBAL' ? 'Worldwide hits' : r.code),
      ];
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                child: Row(
                  children: [
                    Icon(Icons.public_rounded, color: accent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Music Region',
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppTheme.textMuted(isLight),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Text(
                  'Choose the country used for regional song suggestions.',
                  style: TextStyle(
                    color: AppTheme.textMuted(isLight),
                    fontSize: 12.5,
                  ),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (_, i) {
                    final opt = options[i];
                    final selected =
                        currentSetting.toLowerCase() == opt.$1.toLowerCase();
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selected ? accent : AppTheme.textMuted(isLight),
                        size: 20,
                      ),
                      title: Text(
                        opt.$2,
                        style: TextStyle(
                          color: AppTheme.textPrimary(isLight),
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        opt.$3,
                        style: TextStyle(
                          color: AppTheme.textMuted(isLight),
                          fontSize: 12,
                        ),
                      ),
                      onTap: () async {
                        Navigator.pop(ctx);
                        await library.setContentRegion(opt.$1);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}