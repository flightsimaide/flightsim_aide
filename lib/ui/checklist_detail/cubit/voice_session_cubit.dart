import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/checklist/checklist_progress_repository.dart';
import '../../../data/repositories/checklist/checklist_repository.dart';
import '../../../data/repositories/settings/settings_repository.dart';
import '../../../data/repositories/voice/voice_repository.dart';
import '../../../domain/models/checklist/checklist.dart';
import '../../../domain/models/checklist/checklist_progress.dart';
import '../../../domain/models/voice/fo_level.dart';
import '../../../domain/models/voice/spoken_input.dart';
import '../../../domain/models/voice/voice_prompt.dart';
import '../../../domain/use_cases/voice/build_voice_prompt_use_case.dart';
import '../../../domain/use_cases/voice/match_spoken_response_use_case.dart';
import 'voice_session_state.dart';

/// Plays the first officer for one open checklist (D-84, D-132): warns about
/// missed and disagreeing items and, from level 2, reads the next item after
/// every step, listens for the pilot's answer and ticks or skips on it.
///
/// It follows the progress repository, so a tick by hand, by auto-check or by
/// voice is all the same to it. Ticking and skipping go through [_checkNext]
/// and [_skipNext], which the screen wires to the detail cubit, so a spoken
/// answer takes the same path as a tap (a sim that disagrees gives the same
/// warning). Nothing is spoken or heard while the level is off.
class VoiceSessionCubit extends Cubit<VoiceSessionState> {
  /// Creates the cubit for the checklist called [_checklistName].
  VoiceSessionCubit({
    required this._checklistName,
    required this._checklistRepository,
    required this._progressRepository,
    required this._settings,
    required this._voice,
    required this._checkNext,
    required this._skipNext,
    BuildVoicePromptUseCase? prompts,
    MatchSpokenResponseUseCase? matcher,
    this._settleDelay = const Duration(seconds: 1),
  }) : _prompts = prompts ?? const BuildVoicePromptUseCase(),
       _matcher = matcher ?? const MatchSpokenResponseUseCase(),
       super(const VoiceSessionState());

  final String _checklistName;
  final ChecklistRepository _checklistRepository;
  final ChecklistProgressRepository _progressRepository;
  final SettingsRepository _settings;
  final VoiceRepository _voice;
  final void Function() _checkNext;
  final void Function() _skipNext;
  final BuildVoicePromptUseCase _prompts;
  final MatchSpokenResponseUseCase _matcher;

  /// How long the first read waits at the levels that tick by themselves, so
  /// that items already done are ticked rather than read.
  final Duration _settleDelay;
  Timer? _settling;

  final _subscriptions = <StreamSubscription<Object?>>[];
  ChecklistProgress _before = ChecklistProgress();
  FoLevel _level = FoLevel.off;
  VoicePrompt _prompt = VoicePrompt.silent;

  /// What a "yes" would do: the meaning of the last close match.
  SpokenInput? _pending;

  /// True from opening a challenge checklist in auto mode until the pilot says
  /// yes (or ticks something by hand): the voice asked "Ready for ...?" and
  /// reads nothing else meanwhile.
  bool _awaitingReady = false;

  /// Starts following the progress, the settings and the microphone.
  void load() {
    _before = _progressRepository.current;
    _level = _settings.options.firstOfficer;
    _subscriptions
      ..add(_progressRepository.progress.listen(_onProgress))
      ..add(_settings.optionsChanges.listen((o) => _onLevel(o.firstOfficer)))
      ..add(_voice.phrases.listen(_onPhrase));
    if (_level.on) _activate();
  }

  /// The pilot is moving on to another checklist: the voice stops here, before
  /// the next one starts, and says what is left undone on this one. A
  /// checklist nothing was done on was only looked at.
  void leave() {
    if (!state.active) return;
    final checklist = _find();
    final paused = state.paused;
    _deactivate();
    if (checklist == null || paused) return;
    final open = _prompts.openItems(checklist, _progressRepository.current);
    final counts = _progressRepository.current.countsFor(checklist);
    if (open.isEmpty || counts.done + counts.skipped == 0) return;
    unawaited(
      _voice.announce(
        VoicePrompt(utterances: _prompts.missedWarning(checklist, open)),
      ),
    );
  }

  /// Pauses the voice: it stops speaking and ignores everything but
  /// "resume checklist". The screen flashes PAUSED.
  void pause() {
    if (!state.active || state.paused) return;
    _pending = null;
    unawaited(_voice.stopSpeaking());
    emit(state.copyWith(paused: true));
  }

  /// Carries on after a pause by reading the item the voice waits on.
  void resume() {
    if (!state.paused) return;
    emit(state.copyWith(paused: false));
    if (_awaitingReady) {
      _askReady();
    } else {
      _speak(_afterStep());
    }
  }

  Checklist? _find() {
    for (final c
        in _checklistRepository.current?.checklists ?? const <Checklist>[]) {
      if (c.name == _checklistName) return c;
    }
    return null;
  }

  VoicePrompt _afterStep({int? done, List<int> missed = const []}) {
    final checklist = _find();
    if (checklist == null) return VoicePrompt.silent;
    return _prompts.afterStep(
      checklist: checklist,
      progress: _progressRepository.current,
      level: _level,
      done: done,
      missed: missed,
    );
  }

  /// Asks "Ready for ...?" when a challenge checklist opens.
  bool _shouldAskReady() {
    final checklist = _find();
    return _level.reads &&
        !_progressRepository.isManual(_checklistName) &&
        checklist != null &&
        _prompts.startsWithChallenge(checklist, _progressRepository.current);
  }

  void _askReady() {
    final checklist = _find();
    if (checklist == null) return;
    _awaitingReady = true;
    _speak(_prompts.ready(checklist));
  }

  Future<void> _activate() async {
    emit(state.copyWith(active: true));
    if (!_level.reads) return;
    final result = await _voice.startListening();
    if (isClosed || !_level.reads) return;
    emit(state.copyWith(listening: result.isOk, micUnavailable: !result.isOk));
    if (state.paused) return;
    if (_shouldAskReady()) {
      _askReady();
    } else if (_level.autoChecks(userAuto: false)) {
      _settling = Timer(_settleDelay, () {
        _settling = null;
        if (!isClosed && !state.paused) _speak(_afterStep());
      });
    } else {
      _speak(_afterStep());
    }
  }

  void _stopSettling() {
    _settling?.cancel();
    _settling = null;
  }

  void _deactivate() {
    _stopSettling();
    _pending = null;
    _awaitingReady = false;
    _prompt = VoicePrompt.silent;
    unawaited(_voice.stopSpeaking());
    unawaited(_voice.stopListening());
    emit(const VoiceSessionState());
  }

  void _speak(VoicePrompt prompt) {
    _prompt = prompt;
    _pending = null;
    // Saying nothing would cut off what is being said.
    if (prompt.utterances.isNotEmpty) unawaited(_voice.say(prompt));
  }

  void _onLevel(FoLevel next) {
    final was = _level;
    _level = next;
    if (next == was) return;
    if (!next.on) {
      _deactivate();
    } else if (!was.on) {
      unawaited(_activate());
    } else if (next.reads != was.reads) {
      final paused = state.paused;
      _deactivate();
      unawaited(_activate());
      if (paused) pause();
    } else if (!state.paused && !_awaitingReady && _settling == null) {
      _speak(_afterStep());
    }
  }

  void _onProgress(ChecklistProgress now) {
    final before = _before;
    _before = now;
    if (!state.active || state.paused) return;
    final name = _checklistName;
    Set<int> marks(ChecklistProgress p) => p.checked[name] ?? const {};
    Set<int> skips(ChecklistProgress p) => p.skipped[name] ?? const {};
    final changed =
        !_same(marks(now), marks(before)) ||
        !_same(skips(now), skips(before)) ||
        now.switches.length != before.switches.length ||
        now.switches.entries.any((e) => before.switches[e.key] != e.value);
    if (!changed) return;

    final newly = marks(now).difference(marks(before));
    final disagreed = [
      for (final i in newly)
        if (now.isDisagreed(name, i)) i,
    ];
    if (_awaitingReady) {
      // Waiting for "yes": only a tick or skip by hand starts the checklist;
      // auto-check ticking items does not.
      final byHand =
          newly.any((i) => !now.isAutoChecked(name, i)) ||
          !_same(skips(now), skips(before));
      if (!byHand) return;
      _awaitingReady = false;
    }
    // Still waiting before the first read: it says where things stand.
    if (_settling != null && disagreed.isEmpty) return;
    _stopSettling();
    final checklist = _find();
    if (checklist == null) return;
    final waiting = _prompt.waitingFor;
    final done =
        waiting != null &&
            newly.contains(waiting) &&
            !disagreed.contains(waiting)
        ? waiting
        : null;
    // Only a tick can pass over items; an untick is on purpose.
    final missed = newly.isEmpty
        ? <int>[]
        : _prompts
              .passedOver(checklist, now)
              .toSet()
              .difference(_prompts.passedOver(checklist, before).toSet())
              .toList();
    final next = _afterStep(done: done, missed: missed..sort());
    if (disagreed.isNotEmpty) {
      final warning = _prompts.doubleCheck(checklist.items[disagreed.first]);
      _speak(
        VoicePrompt(
          utterances: [...warning.utterances, ...next.utterances],
          waitingFor: next.waitingFor,
          waitingForChallenge: next.waitingForChallenge,
          complete: next.complete,
        ),
      );
      return;
    }
    // Ticks that change nothing for the voice (items already done, ticked
    // after the one it is reading) must not make it start again.
    final same =
        newly.isNotEmpty &&
        done == null &&
        missed.isEmpty &&
        next.waitingFor == waiting &&
        next.complete == _prompt.complete &&
        (waiting != null || next.complete);
    if (!same) _speak(next);
  }

  static bool _same(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);

  void _onPhrase(String heard) {
    if (!state.active || !_level.reads) return;
    final checklist = _find();
    final waiting = _prompt.waitingFor;
    final result = checklist != null && waiting != null
        ? checklist.items[waiting].result
        : '';
    final input = _matcher.match(heard, itemResult: result);
    if (_awaitingReady && !state.paused) {
      switch (input) {
        case SpokenYes():
          _awaitingReady = false;
          _speak(_afterStep());
        case SpokenPause():
          pause();
        default:
      }
      return;
    }
    if (state.paused) {
      switch (input) {
        case SpokenResume():
          resume();
        case SpokenCloseMatch(:final phrase, :final meant)
            when meant is SpokenResume:
          _pending = meant;
          unawaited(_voice.say(_prompts.didYouMean(phrase)));
        case SpokenYes() when _pending is SpokenResume:
          _pending = null;
          resume();
        default:
      }
      return;
    }
    switch (input) {
      case SpokenCloseMatch(:final phrase, :final meant):
        _pending = meant;
        unawaited(_voice.say(_prompts.didYouMean(phrase)));
      case SpokenYes():
        final meant = _pending;
        _pending = null;
        if (meant != null) _apply(meant);
      case SpokenNo():
        if (_pending != null) _speak(_afterStep());
      default:
        _apply(input);
    }
  }

  void _apply(SpokenInput input) {
    final waiting = _prompt.waitingFor != null;
    switch (input) {
      case SpokenAnswer() when waiting:
        _pending = null;
        _checkNext();
      case SpokenSkip() when waiting:
        _pending = null;
        _skipNext();
      case SpokenPause():
        pause();
      default:
    }
  }

  @override
  Future<void> close() async {
    _stopSettling();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    if (state.active) {
      unawaited(_voice.stopSpeaking());
      unawaited(_voice.stopListening());
    }
    return super.close();
  }
}
