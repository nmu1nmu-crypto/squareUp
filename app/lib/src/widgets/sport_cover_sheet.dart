import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../theme.dart';

/// What was picked on [showSportCoverSheet].
sealed class CoverChoice {}

/// Switch the group to this sport and its cover photo.
class SportCover extends CoverChoice {
  SportCover(this.sport);
  final Sport sport;
}

/// Pick a photo of the group's own.
class OwnPhoto extends CoverChoice {}

/// "Change cover" for a Sport group: every sport's photo, plus the group's
/// own photo. Null if dismissed.
Future<CoverChoice?> showSportCoverSheet(
  BuildContext context, {
  Sport? current,
}) => showModalBottomSheet<CoverChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: context.sq.card,
  builder: (context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text('Change cover', style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Pick the sport, or use a photo of your own.',
              style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
            ),
            const SizedBox(height: 14),
            ListTile(
              key: const Key('cover-own-photo'),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: context.sq.canvas,
                child: Icon(Icons.photo_camera_outlined, color: context.sq.ink),
              ),
              title: const Text('Use my own photo'),
              onTap: () => Navigator.pop(context, OwnPhoto()),
            ),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.15,
              children: [
                for (final s in Sport.values)
                  _SportTile(
                    sport: s,
                    selected: s == current,
                    onTap: () => Navigator.pop(context, SportCover(s)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  },
);

class _SportTile extends StatelessWidget {
  const _SportTile({
    required this.sport,
    required this.selected,
    required this.onTap,
  });

  final Sport sport;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return InkWell(
      key: Key('cover-sport-${sport.name}'),
      borderRadius: radius,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected ? context.sq.green : Colors.transparent,
            width: 3,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                sport.coverAsset,
                fit: BoxFit.cover,
                cacheWidth: 300,
                errorBuilder: (_, _, _) => ColoredBox(color: context.sq.canvas),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xB3000000)],
                    stops: [0.4, 1],
                  ),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 6,
                child: Row(
                  children: [
                    Icon(sport.icon, color: Colors.white, size: 16),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        sport.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
