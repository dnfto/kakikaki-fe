# Analytics and Japanese dictation

Firebase Analytics already existed in the app. The new integration enables
production collection (dev flavor excluded), fixed screen names, and aggregate
funnel events. No diary text, transcripts, diary IDs or account IDs are sent by
these events. Advertising consent signals are disabled.

## Analytics console
Confirm the Firebase project is linked to Google Analytics, and verify events
from a real development/test device in DebugView before relying on reporting.
GA4 Explorations -> Funnel exploration:
- diary_write_started -> diary_feedback_requested -> diary_created
- mock_exam_started -> mock_exam_completed
- diary_dictation_started -> diary_dictation_inserted

diary_write_exited records an editor dismissal before save or submission.
Backgrounding or killing the process is not guaranteed to send exit events;
use funnel drop-off and GA4 engagement metrics instead of interpreting the
exit count alone as bounce rate.

## A/B testing
In Firebase Remote Config, use the Boolean parameter
`diary_editor_compact`: false (control, five initial editor lines) and true
(compact, three initial lines). Default is false. The app activates previously
fetched values at launch and fetches updates without delaying the editor.
In Firebase A/B Testing create a Remote Config experiment, target the intended
app platforms/version, and select diary_created or diary_feedback_requested as
the objective. The app reports editor_variant for analysis. The experiment is
not automatically started; choose allocation and publish it in the console.

Reference: https://firebase.google.com/docs/ab-testing/abtest-config

## Dictation
The microphone button requests device speech recognition only on user action,
selects Japanese recognition, inserts the finalized result at the current
selection, and respects the existing character limit. A session is limited
to 30 seconds and stops on silence or manual stop. Backgrounding cancels
capture. The operating system may use its speech recognition provider over
the network; no audio or transcript is submitted to Kakikaki analytics.
Test microphone permissions and Japanese recognition on a physical iOS and
Android device. Review app store privacy disclosures before distribution.
