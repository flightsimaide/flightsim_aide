import '../../models/checklist/checklist.dart';
import '../../models/checklist/checklist_item.dart';
import '../../models/checklist/checklist_progress.dart';
import '../../models/checklist/flight_mark.dart';
import '../../models/voice/fo_level.dart';
import '../../models/voice/voice_prompt.dart';

/// Works out what the first officer says after a step, and what it waits for
/// (D-132, `GRAMMAR.md` section 5d). Pure Dart.
///
/// A step is a tick by the pilot, a spoken answer, or one pass of auto-check
/// that ticked some items. By level, the first officer then:
///
/// - from level 1, names the items the pilot has just passed over;
/// - at level 4, says the result of the item it was waiting on, once that item
///   is done;
/// - from level 2, reads the next unticked row as its label only, and says
///   "Checklist complete" when there is none left.
///
/// Items ticked without having been read are not spoken.
class BuildVoicePromptUseCase {
  /// Creates the use case.
  const BuildVoicePromptUseCase();

  /// Above this many missed items the voice only counts them.
  static const spokenRunLimit = 2;

  /// What to say after a step on [checklist]. [progress] is the state after
  /// it; [done] is the item the voice was waiting on, when the step ticked it;
  /// [missed] are the items newly passed over.
  VoicePrompt afterStep({
    required Checklist checklist,
    required ChecklistProgress progress,
    required FoLevel level,
    int? done,
    List<int> missed = const [],
  }) {
    if (!level.on) return VoicePrompt.silent;
    final utterances = <VoiceUtterance>[...missedWarning(checklist, missed)];
    if (level.responds && done != null && done < checklist.items.length) {
      final result = checklist.items[done].result;
      if (result.isNotEmpty) utterances.add(VoiceUtterance(_say(result)));
    }
    if (!level.reads) return VoicePrompt(utterances: utterances);

    final next = _pointer(checklist, progress);
    if (next == null) {
      if (_isComplete(checklist, progress)) {
        utterances.add(const VoiceUtterance('Checklist complete'));
        return VoicePrompt(utterances: utterances, complete: true);
      }
      return VoicePrompt(utterances: utterances);
    }
    final item = checklist.items[next];
    utterances.add(VoiceUtterance(_say(item.label)));
    return VoicePrompt(
      utterances: utterances,
      waitingFor: next,
      waitingForChallenge: item.challenge,
    );
  }

  /// Each item by name as missed for one or two, a count for more.
  List<VoiceUtterance> missedWarning(Checklist checklist, List<int> missed) {
    if (missed.length > spokenRunLimit) {
      return [VoiceUtterance('${missed.length} items missed')];
    }
    return [
      for (final index in missed)
        VoiceUtterance('${_say(checklist.items[index].label)} missed'),
    ];
  }

  /// The items passed over: shown check items, neither ticked nor skipped,
  /// above a ticked one.
  List<int> passedOver(Checklist checklist, ChecklistProgress progress) {
    var last = -1;
    for (var i = 0; i < checklist.items.length; i++) {
      if (progress.isChecked(checklist.name, i)) last = i;
    }
    return [
      for (final i in openItems(checklist, progress))
        if (i < last) i,
    ];
  }

  /// Every shown check item that is neither ticked nor skipped.
  List<int> openItems(Checklist checklist, ChecklistProgress progress) => [
    for (var i = 0; i < checklist.items.length; i++)
      if (checklist.items[i].isCheckable &&
          progress.isEnabled(checklist, i) &&
          !progress.isChecked(checklist.name, i) &&
          !progress.isSkipped(checklist.name, i))
        i,
  ];

  /// The title as it is spoken: the word "challenge" is dropped, all-capital
  /// words are read as words, and it ends with "checklist" (`CHALLENGE BEFORE
  /// START` is "before start checklist").
  static String spokenTitle(Checklist checklist) {
    var title = checklist.title.isEmpty ? checklist.name : checklist.title;
    title = title
        .replaceAll(RegExp(r'\bchallenge\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (title.isEmpty) return 'checklist';
    return title.endsWith('checklist') ? title : '$title checklist';
  }

  /// "Ready for <title>?", asked when a challenge checklist is opened in auto
  /// mode; the pilot answers yes to start.
  VoicePrompt ready(Checklist checklist) => VoicePrompt(
    utterances: [VoiceUtterance('Ready for ${spokenTitle(checklist)}?')],
  );

  /// Whether the next row to do on [checklist] is a challenge row, so the
  /// voice asks if the pilot is ready before it starts.
  bool startsWithChallenge(Checklist checklist, ChecklistProgress progress) {
    final next = _pointer(checklist, progress);
    return next != null && checklist.items[next].challenge;
  }

  /// What to say when the pilot's tick or answer disagrees with the sim.
  VoicePrompt doubleCheck(ChecklistItem item) => VoicePrompt(
    utterances: [VoiceUtterance('Double check ${_say(item.label)}')],
  );

  /// The question after a close match.
  VoicePrompt didYouMean(String phrase) =>
      VoicePrompt(utterances: [VoiceUtterance('Did you mean $phrase?')]);

  /// The first enabled, unticked, unskipped check item at or after the cursor.
  int? _pointer(Checklist checklist, ChecklistProgress progress) {
    for (
      var i = progress.cursorOf(checklist.name);
      i < checklist.items.length;
      i++
    ) {
      if (checklist.items[i].isCheckable &&
          progress.isEnabled(checklist, i) &&
          !progress.isChecked(checklist.name, i) &&
          !progress.isSkipped(checklist.name, i)) {
        return i;
      }
    }
    return null;
  }

  /// Whether every enabled check item is ticked or skipped.
  bool _isComplete(Checklist checklist, ChecklistProgress progress) {
    var total = 0;
    var done = 0;
    for (var i = 0; i < checklist.items.length; i++) {
      if (!checklist.items[i].isCheckable ||
          !progress.isEnabled(checklist, i)) {
        continue;
      }
      total++;
      if (progress.isChecked(checklist.name, i) ||
          progress.isSkipped(checklist.name, i)) {
        done++;
      }
    }
    return total > 0 && done == total;
  }

  /// Text for speech: an all-capital word of four or more letters is lower
  /// case, so the voice reads it as a word and does not spell it. Shorter
  /// ones (`ENG`, `OAT`) stay as they are.
  static String _say(String text) => FlightMark.strip(text).replaceAllMapped(
    RegExp(r'\b[A-Z]{4,}\b'),
    (m) => m.group(0)!.toLowerCase(),
  );
}
