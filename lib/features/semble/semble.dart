/// Semble (private practice bookings), kept as an isolated feature.
///
/// The rest of the app, the Calendar included, imports only this file:
/// `make check` rejects any other import of `lib/features/semble/`
/// (tools/check_feature_boundaries.py). What the Calendar needs is listed
/// here and nowhere else: the availability layer and its bands, the amber
/// edge and conflict check, the booking entries shown on events, the block
/// flow and the settings page.
///
/// Switch off with `--dart-define=SEMBLE=false`: no settings entry, no rule
/// or booking is loaded, no conflict is notified. Stored keys, cached rules
/// and preferences are left as they are. See docs/architecture/SEMBLE.md.
library;

import '../../services/platform_runtime_native.dart'
    if (dart.library.js_interop) '../../services/platform_runtime_web.dart';
import 'semble_flag.dart';

export 'domain/semble_bookings.dart'
    show
        estimateWithSembleBookings,
        SembleBooking,
        SembleBookingEntry,
        SembleOutcome,
        isSembleCalendar,
        sembleBlockFor,
        sembleBookingPrefix;
export 'semble_flag.dart';
export 'services/semble_cancellations.dart' show SembleCancellations;
export 'services/semble_client.dart'
    show SembleClient, SembleException, SembleFailure;
export 'services/semble_conflicts.dart' show SembleConflicts;
export 'services/semble_dna.dart' show SembleDnaQuestions;
export 'services/semble_layer.dart' show SembleLayer, SembleVisitDna;
export 'services/semble_settings.dart' show SembleSettings;
export 'ui/agenda_semble_layer.dart' show AgendaSembleBands, SemblePalette;
export 'ui/semble_block.dart' show createSembleBlock;
export 'ui/semble_settings_view.dart' show SembleSettingsView;

/// The feature is compiled in and this platform can use it: the phone (key
/// in the Android Keystore) and, from build 326, the browser.
bool get sembleAvailable => sembleEnabled && sembleSupported;
