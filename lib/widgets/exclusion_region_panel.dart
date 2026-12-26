import 'package:fluent_ui/fluent_ui.dart';

import '../services/exclusion_region_service.dart';
import '../services/screen_overlay_service.dart';

Future<void> addExclusionRegionByPicker() async {
  final sel = await ScreenOverlayService.instance.startAreaSelect();
  if (sel == null) return;
  final (x1, y1, x2, y2) = sel;
  final x = x1 < x2 ? x1 : x2;
  final y = y1 < y2 ? y1 : y2;
  final w = (x2 - x1).abs();
  final h = (y2 - y1).abs();
  if (w < 2 || h < 2) return;
  await ExclusionRegionService.instance.addRect(x, y, w, h);
}

class ExclusionRegionList extends StatelessWidget {
  const ExclusionRegionList({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ExclusionRegionService.instance;
    final muted = FluentTheme.of(context).resources.textFillColorSecondary;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final regions = service.regions;
        if (regions.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('还没有排除区域', style: TextStyle(fontSize: 12, color: muted)),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final region in regions)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Icon(FluentIcons.blocked, size: 13, color: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${region.x}, ${region.y}  ${region.w}×${region.h}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  ToggleSwitch(
                    checked: region.enabled,
                    onChanged: (v) => service.setEnabled(region.id, v),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: '删除',
                    child: IconButton(
                      icon: Icon(FluentIcons.delete, size: 13, color: muted),
                      onPressed: () => service.remove(region.id),
                    ),
                  ),
                ]),
              ),
          ],
        );
      },
    );
  }
}

class ExclusionRegionCard extends StatelessWidget {
  const ExclusionRegionCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const Card(
      padding: EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('排除区域', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          Spacer(),
          Button(
            onPressed: addExclusionRegionByPicker,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.crop, size: 13),
              SizedBox(width: 6),
              Text('框选排除'),
            ]),
          ),
        ]),
        SizedBox(height: 8),
        ExclusionRegionList(),
      ]),
    );
  }
}

Future<void> showExclusionRegionDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => ContentDialog(
      title: const Text('排除区域'),
      constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Spacer(),
            Button(
              onPressed: addExclusionRegionByPicker,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(FluentIcons.crop, size: 13),
                SizedBox(width: 6),
                Text('框选排除'),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: const SingleChildScrollView(child: ExclusionRegionList()),
          ),
        ]),
      ),
      actions: [
        Button(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
      ],
    ),
  );
}
