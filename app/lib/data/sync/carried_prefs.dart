import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../../features/journeys/journeys_providers.dart';
import '../../features/settings/theme_mode_provider.dart';

/// The settings notifiers read SharedPreferences once, in build. After a merge
/// writes prefs underneath them (a file import or an iCloud pull), they must
/// rebuild to show the adopted values.
///
/// Must cover every key in `ProgressSnapshot.prefKeys`.
///
/// Takes `invalidate` rather than a ref so a `WidgetRef` and a provider `Ref`
/// can both call it.
void invalidateCarriedPrefs(void Function(ProviderOrFamily) invalidate) {
  invalidate(themeModeProvider);
  invalidate(autoplayProvider);
  invalidate(showLessonTextProvider);
  invalidate(normalizeVolumeProvider);
  invalidate(levelFilterProvider);
  invalidate(seenCoachMarksProvider);
}
