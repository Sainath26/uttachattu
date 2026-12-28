import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'copy.dart';
import 'haptics.dart';
import 'look.dart';
import 'mic.dart';
import 'profiles.dart';

enum AskPhase { idle, listening, hearing, answering }

class Exchange {
  const Exchange(this.question, this.answer);
  final String question;
  final Record answer;
}

/// Everything needed to call the API for the scan on screen.
typedef ScanAccess = ({String id, String token, Record base});

/// Runs questions for one scan. Nothing here is saved.
class Asking extends ChangeNotifier {
  Asking(this.api, this.mic, this.access);
  final ScanApi api;
  final Mic mic;
  final ScanAccess? Function() access;

  static const longest = 15;
  static const shortest = Duration(milliseconds: 500);

  final List<Exchange> exchanges = [];
  AskPhase phase = AskPhase.idle;
  String? problem;
  String? pending;
  Person? person;
  double level = 0;
  int left = longest;

  int _attempt = 0;
  bool _closed = false;
  Future<void> Function()? _again;
  Future<void>? _starting;
  Timer? _clock;
  final _held = Stopwatch();

  bool get busy => phase != AskPhase.idle;

  void _show(void Function() change) {
    if (_closed) return;
    change();
    notifyListeners();
  }

  void choosePerson(Person? next) => _show(() => person = next);

  /// Forget earlier answers, because the label or language has changed.
  void clear({bool everyone = false}) {
    stopWaiting();
    _show(() {
      exchanges.clear();
      problem = null;
      _again = null;
      if (everyone) person = null;
    });
  }

  /// Cancel a recording or a pending answer.
  void stopWaiting() {
    _attempt++;
    _clock?.cancel();
    if (phase == AskPhase.listening) unawaited(_quietly(mic.cancel));
    _show(() {
      phase = AskPhase.idle;
      pending = null;
    });
  }

  Future<void> _quietly(Future<void> Function() work) async {
    try {
      await _starting;
      await work();
    } catch (_) {
      // The recorder may not have started.
    }
  }

  Future<void> retry() async => _again?.call();
  bool get canRetry => _again != null;

  Future<void> ask(String text) => _send(text.trim(), {'text': text.trim()});

  Future<void> suggest(String key, String shown) =>
      _send(shown, {'suggestion': key});

  Future<void> _send(String shown, Record input) async {
    final scan = access();
    if (scan == null || shown.isEmpty || busy) return;
    final attempt = ++_attempt;
    final last = exchanges.lastOrNull?.answer['answerId'];
    _show(() {
      phase = AskPhase.answering;
      pending = shown;
      problem = null;
    });
    try {
      final answer = await api.ask(scan.id, scan.token, {
        ...scan.base,
        ...input,
        if (person case final chosen?) 'profile': chosen.codes,
        if (input.containsKey('text') && last != null) 'followsAnswerId': last,
      });
      if (attempt != _attempt) return;
      Haptics.answerReady();
      _show(() {
        exchanges.add(Exchange(shown, answer));
        pending = null;
        phase = AskPhase.idle;
        _again = null;
      });
    } catch (error) {
      if (attempt != _attempt) return;
      Haptics.failed();
      _show(() {
        phase = AskPhase.idle;
        problem = failure(error) == 'expired'
            ? 'expired'
            : error is ScanError && error.code == 'question_limit'
            ? 'askLimit'
            : 'askFailed';
        _again = problem == 'askFailed' ? () => _send(shown, input) : null;
      });
    }
  }

  Future<void> listen() async {
    if (busy || access() == null) return;
    final attempt = ++_attempt;
    if (!await _allowed(false)) {
      if (attempt == _attempt) _show(() => problem = 'micRefused');
      return;
    }
    if (attempt != _attempt) return;
    _held
      ..reset()
      ..start();
    _show(() {
      phase = AskPhase.listening;
      problem = null;
      pending = null;
      left = longest;
      level = 0;
    });
    Haptics.listening();
    _starting = Future<void>.delayed(
      Haptics.settle,
    ).then((_) => mic.start((loud) => _show(() => level = loud)));
    try {
      await _starting;
    } catch (_) {
      if (attempt == _attempt) {
        _show(() {
          phase = AskPhase.idle;
          problem = 'micRefused';
        });
      }
      return;
    }
    if (attempt != _attempt || phase != AskPhase.listening) return;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      _show(() => left--);
      if (left <= 0) unawaited(finish());
    });
  }

  Future<bool> _allowed(bool ask) async {
    try {
      return await mic.allowed(ask: ask);
    } catch (_) {
      return false;
    }
  }

  /// Ask Android for the microphone.
  Future<void> requestMic() async {
    if (!await _allowed(true)) {
      _show(() => problem = 'micRefused');
    } else {
      _show(() => problem = 'holdToTalk');
    }
  }

  Future<void> finish() async {
    if (phase != AskPhase.listening) {
      _attempt++; // released before the recorder was ready
      return;
    }
    _clock?.cancel();
    if (_held.elapsed < shortest) {
      Haptics.cancelled();
      stopWaiting();
      _show(() => problem = 'holdToTalk');
      return;
    }
    final attempt = ++_attempt;
    Haptics.questionSent();
    _show(() => phase = AskPhase.hearing);
    final scan = access();
    try {
      await _starting;
      final audio = await mic.stop();
      if (attempt != _attempt || scan == null) return;
      final reply = await api.transcribe(scan.id, scan.token, scan.base, audio);
      if (attempt != _attempt) return;
      phase = AskPhase.idle;
      await ask(reply['transcript'] as String);
    } catch (error) {
      if (attempt != _attempt) return;
      Haptics.failed();
      _show(() {
        phase = AskPhase.idle;
        _again = null;
        problem = error is ScanError && error.code == 'speech_not_heard'
            ? 'notHeard'
            : 'askFailed';
      });
    }
  }

  @override
  void dispose() {
    _closed = true;
    _clock?.cancel();
    if (phase == AskPhase.listening) unawaited(_quietly(mic.cancel));
    super.dispose();
  }
}

/// The fixed bar under the result: who it is for, suggestions, text and voice.
class AskBar extends StatefulWidget {
  const AskBar({
    super.key,
    required this.asking,
    required this.locale,
    required this.suggestions,
    this.packSize,
    required this.canType,
    required this.canSpeak,
    required this.onStart,
  });
  final Asking asking;
  final String locale;
  final List<String> suggestions;

  /// Shown beside the sugar question, such as "200 g".
  final String? packSize;
  final bool canType;
  final bool canSpeak;

  /// Called when a new question starts, so that audio can stop.
  final VoidCallback onStart;

  @override
  State<AskBar> createState() => AskBarState();
}

class AskBarState extends State<AskBar> {
  final text = TextEditingController();
  final focus = FocusNode();
  Offset? pressed;

  String suggestion(String key) => [
    tr('s_$key'),
    if (key == 'sugar_pack' && widget.packSize != null) '(${widget.packSize})',
  ].join(' ');

  Asking get asking => widget.asking;
  String tr(String key) => wording(widget.locale, key);

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  /// Put a question back in the field so it can be corrected.
  void edit(String question) {
    asking.stopWaiting();
    text.text = question;
    focus.requestFocus();
  }

  void send() {
    if (text.text.trim().isEmpty || asking.busy) return;
    widget.onStart();
    unawaited(asking.ask(text.text));
    text.clear();
    focus.unfocus();
  }

  /// Android asks for the microphone once, at the first press. The shopper
  /// then presses again to talk.
  Future<bool> micSettled() async {
    if (await asking._allowed(false)) return true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('micAsked') ?? false) return true;
    await prefs.setBool('micAsked', true);
    await asking.requestMic();
    return false;
  }

  Future<void> press() async {
    if (asking.busy) return;
    widget.onStart();
    focus.unfocus();
    if (!await micSettled()) return;
    if (pressed == null && !tapMode) {
      asking._show(() => asking.problem = 'holdToTalk');
      return;
    }
    await asking.listen();
    if (pressed == null && !tapMode && asking.phase == AskPhase.listening) {
      await asking.finish();
    }
  }

  bool get tapMode => MediaQuery.accessibleNavigationOf(context);

  void release() {
    if (pressed == null) return;
    pressed = null;
    if (asking.phase == AskPhase.listening) unawaited(asking.finish());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: asking,
    builder: (context, _) {
      final theme = Theme.of(context);
      final listening = asking.phase == AskPhase.listening;
      const sides = EdgeInsets.symmetric(horizontal: 16);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: sides, child: status(theme)),
          if (!asking.busy)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: sides,
              child: Row(
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.person_outline, size: 18),
                    label: Text(
                      asking.person == null
                          ? tr('who')
                          : '${tr('forPerson')}: ${asking.person!.name}',
                    ),
                    onPressed: choosePerson,
                  ),
                  for (final key in widget.suggestions.take(3)) ...[
                    const SizedBox(width: 8),
                    ActionChip(
                      label: Text(suggestion(key)),
                      onPressed: () {
                        widget.onStart();
                        unawaited(asking.suggest(key, suggestion(key)));
                      },
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 6),
          Padding(
            padding: sides,
            child: Row(
              children: [
                if (widget.canType)
                  Expanded(
                    child: listening
                        ? meter(theme)
                        : TextField(
                            controller: text,
                            focusNode: focus,
                            maxLength: 300,
                            minLines: 1,
                            maxLines: 3,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => send(),
                            decoration: InputDecoration(
                              hintText: tr('askHint'),
                              counterText: '',
                              filled: true,
                              fillColor: paper,
                              border: rounded,
                              enabledBorder: rounded,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                              suffixIcon: IconButton(
                                tooltip: tr('askSend'),
                                onPressed: asking.busy ? null : send,
                                icon: const Icon(Icons.arrow_upward),
                              ),
                            ),
                          ),
                  ),
                if (widget.canSpeak) ...[const SizedBox(width: 8), mic(theme)],
              ],
            ),
          ),
        ],
      );
    },
  );

  static final rounded = OutlineInputBorder(
    borderRadius: BorderRadius.circular(26),
    borderSide: BorderSide.none,
  );

  void choosePerson() {
    widget.onStart();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => PeopleSheet(
          locale: widget.locale,
          selected: asking.person,
          onSelect: asking.choosePerson,
        ),
      ),
    );
  }

  Widget status(ThemeData theme) {
    final line = switch (asking.phase) {
      AskPhase.listening => tr('releaseToSend'),
      AskPhase.hearing => tr('hearing'),
      AskPhase.answering => tr('answering'),
      AskPhase.idle => asking.problem == null ? null : tr(asking.problem!),
    };
    if (line == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (asking.phase == AskPhase.hearing ||
                asking.phase == AskPhase.answering)
              LinearProgressIndicator(
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(line),
                if (asking.busy)
                  TextButton(
                    onPressed: asking.stopWaiting,
                    child: Text(tr('cancel')),
                  )
                else if (asking.problem == 'micRefused')
                  TextButton(
                    onPressed: asking.mic.openSettings,
                    child: Text(tr('openSettings')),
                  )
                else if (asking.canRetry)
                  TextButton(
                    onPressed: asking.retry,
                    child: Text(tr('tryAgain')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget meter(ThemeData theme) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
    decoration: BoxDecoration(
      color: paper,
      borderRadius: BorderRadius.circular(26),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${tr('listening')} ${asking.left} ${tr('secondsLeft')}'),
        const SizedBox(height: 6),
        VoiceWave(level: asking.level),
      ],
    ),
  );

  Widget mic(ThemeData theme) {
    final listening = asking.phase == AskPhase.listening;
    final waiting = asking.busy && !listening;
    final button = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: listening
            ? theme.colorScheme.error
            : waiting
            ? theme.disabledColor
            : theme.colorScheme.primary,
      ),
      child: Icon(
        listening && tapMode ? Icons.stop : Icons.mic,
        color: Colors.white,
      ),
    );
    void tap() {
      if (listening) {
        unawaited(asking.finish());
      } else {
        unawaited(press());
      }
    }

    return Semantics(
      button: true,
      enabled: !waiting,
      label: tr(tapMode ? 'micTap' : 'mic'),
      onTap: waiting || !tapMode ? null : tap,
      child: ExcludeSemantics(
        child: tapMode
            ? GestureDetector(onTap: waiting ? null : tap, child: button)
            : Listener(
                onPointerDown: (event) {
                  if (asking.busy) return;
                  pressed = event.position;
                  unawaited(press());
                },
                onPointerMove: (event) {
                  final from = pressed;
                  if (from != null && (event.position - from).distance > 90) {
                    pressed = null;
                    if (asking.phase == AskPhase.listening) {
                      Haptics.cancelled();
                    }
                    asking.stopWaiting();
                  }
                },
                onPointerUp: (_) => release(),
                onPointerCancel: (_) {
                  pressed = null;
                  if (asking.phase == AskPhase.listening) asking.stopWaiting();
                },
                child: button,
              ),
      ),
    );
  }
}

/// Starts or stops reading aloud, with a spinner while the audio loads.
class ListenButton extends StatelessWidget {
  const ListenButton({
    super.key,
    required this.locale,
    required this.loading,
    required this.playing,
    required this.onPressed,
    this.compact = false,
  });
  final String locale;
  final bool loading;
  final bool playing;
  final VoidCallback onPressed;

  /// Only the symbol, for the title line of a card.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final label = wording(locale, playing ? 'stop' : 'listen');
    final icon = loading
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(playing ? Icons.stop : Icons.volume_up_outlined);
    if (compact) {
      return IconButton(
        tooltip: label,
        onPressed: loading ? null : onPressed,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(48),
          backgroundColor: playing ? leaf : pale,
          foregroundColor: playing ? Colors.white : leaf,
          disabledBackgroundColor: pale,
        ),
        icon: icon,
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        onPressed: loading ? null : onPressed,
        icon: icon,
        label: Text(label),
      ),
    );
  }
}

/// The shopper's own words, on the right as in a chat.
class QuestionBubble extends StatelessWidget {
  const QuestionBubble({
    super.key,
    required this.question,
    required this.editLabel,
    this.onEdit,
  });
  final String question;
  final String editLabel;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 20, start: 32),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (onEdit != null)
            IconButton(
              tooltip: editLabel,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(20),
                  topEnd: Radius.circular(20),
                  bottomStart: Radius.circular(20),
                  bottomEnd: Radius.circular(4),
                ),
              ),
              child: Text(
                question,
                style: const TextStyle(
                  color: mango,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What an ingredient is, opened from its chip.
class ExplanationSheet extends StatelessWidget {
  const ExplanationSheet({
    super.key,
    required this.locale,
    required this.name,
    required this.explanation,
  });
  final String locale;
  final String name;
  final Record explanation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sources = (explanation['references'] as List)
        .map((source) => (source as Record)['title'])
        .toSet()
        .join(', ');
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: theme.textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(
              explanation['text'] as String,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
            const SizedBox(height: 12),
            if (explanation['draft'] == true)
              Text(wording(locale, 'draft'), style: theme.textTheme.bodySmall),
            Text(
              '${wording(locale, 'sources')}: $sources',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// One question and its answer.
class AnswerCard extends StatelessWidget {
  const AnswerCard({
    super.key,
    required this.exchange,
    required this.locale,
    required this.newest,
    required this.loading,
    required this.playing,
    required this.onEdit,
    required this.onProof,
    required this.onListen,
  });
  final Exchange exchange;
  final String locale;
  final bool newest;
  final bool loading;
  final bool playing;
  final VoidCallback onEdit;
  final void Function(List<String> factIds) onProof;
  final VoidCallback onListen;

  String tr(String key) => wording(locale, key);

  String understood() {
    final plan = exchange.answer['understood'] as Record;
    final topic = plan['topic'] as String;
    final target = plan['target'] as String;
    final portion = plan['portion'] as Record?;
    const nutrients = {
      'total_sugars': 'totalSugars',
      'added_sugars': 'addedSugars',
    };
    final names = switch (topic) {
      'health_condition' => (plan['conditions'] as List).cast<String>(),
      'nutrient_amount' => [
        for (final id in (plan['nutrients'] as List).cast<String>())
          nutrients[id] ?? id,
      ],
      'allergen' => [target.startsWith('a_') ? target : 't_allergen'],
      _ => ['t_$topic'],
    };
    final kind = portion?['kind'] as String?;
    return [
      ...names.map(tr),
      if (portion != null)
        [
          if (kind == 'whole_pack') tr('whole'),
          if (kind == 'serve') tr('serving'),
          if (kind == 'half_pack' || kind == 'quarter_pack') tr(kind!),
          '${portion['quantity']} ${portion['unit']}',
        ].join(' '),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sentences = (exchange.answer['sentences'] as List).cast<Record>();
    final references = (exchange.answer['references'] as List).cast<Record>();
    return Semantics(
      container: true,
      liveRegion: newest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QuestionBubble(
            question: exchange.question,
            editLabel: tr('editQuestion'),
            onEdit: newest ? onEdit : null,
          ),
          const SizedBox(height: 10),
          Panel(
            children: [
              Text(
                '${tr('understood')}: ${understood()}',
                style: theme.textTheme.bodySmall,
              ),
              for (final (index, sentence) in sentences.indexed)
                line(theme, sentence, index == 0),
              if (references.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(tr('sources'), style: theme.textTheme.labelLarge),
                for (final source in references)
                  Text(
                    source['title'] as String,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
              if (exchange.answer['playback'] == true) ...[
                const SizedBox(height: 12),
                ListenButton(
                  locale: locale,
                  loading: loading,
                  playing: playing,
                  onPressed: onListen,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget line(ThemeData theme, Record sentence, bool first) {
    final facts = (sentence['factIds'] as List).cast<String>();
    final origin = switch (sentence['origin']) {
      'printed' => tr('fromLabel'),
      'calculated' => tr('calculated'),
      'reference' => tr('reference'),
      _ => null,
    };
    final symbol = switch (sentence['origin']) {
      'printed' => Icons.article_outlined,
      'calculated' => Icons.calculate_outlined,
      _ => Icons.menu_book_outlined,
    };
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sentence['text'] as String,
                  style: first
                      ? theme.textTheme.titleLarge
                      : theme.textTheme.bodyLarge,
                ),
                if (origin != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Icon(symbol, size: 18, color: soft),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(origin, style: theme.textTheme.bodySmall),
                        ),
                      ],
                    ),
                  ),
                if (facts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      tr('showProof'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                if (sentence['draft'] == true)
                  Text(tr('draft'), style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (facts.isNotEmpty)
            Icon(Icons.chevron_right, color: theme.colorScheme.primary),
        ],
      ),
    );
    if (facts.isEmpty) return content;
    return InkWell(
      onTap: () => onProof(facts),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: content,
      ),
    );
  }
}

/// The printed words behind a sentence, and where they are on the photo.
class ProofSheet extends StatelessWidget {
  const ProofSheet({
    super.key,
    required this.locale,
    required this.facts,
    required this.photos,
  });
  final String locale;
  final List<Record> facts;
  final Map<String, Uint8List> photos;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            wording(locale, 'original'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final fact in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SelectableText(fact['original'] as String),
            ),
          for (final panel in {for (final fact in facts) fact['panelId']})
            if (photos[panel] case final photo?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedPhoto(
                  photo: photo,
                  regions: [
                    for (final fact in facts)
                      if (fact['panelId'] == panel && fact['region'] != null)
                        (fact['region'] as List)
                            .cast<num>()
                            .map((v) => v.toDouble())
                            .toList(),
                  ],
                ),
              ),
        ],
      ),
    ),
  );
}

class OutlinedPhoto extends StatelessWidget {
  const OutlinedPhoto({super.key, required this.photo, required this.regions});
  final Uint8List photo;
  final List<List<double>> regions;

  @override
  Widget build(BuildContext context) => CustomPaint(
    // The photo sets the size, so 0 to 1 positions map straight onto it.
    foregroundPainter: _Outline(regions),
    child: Image.memory(photo, fit: BoxFit.fitWidth),
  );
}

class _Outline extends CustomPainter {
  const _Outline(this.regions);
  final List<List<double>> regions;

  @override
  void paint(Canvas canvas, Size size) {
    for (final r in regions) {
      final box = Rect.fromLTRB(
        r[0] * size.width,
        r[1] * size.height,
        r[2] * size.width,
        r[3] * size.height,
      ).inflate(4);
      final shape = RRect.fromRectAndRadius(box, const Radius.circular(6));
      canvas
        ..drawRRect(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = Colors.white,
        )
        ..drawRRect(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xffc62828),
        );
    }
  }

  @override
  bool shouldRepaint(_Outline old) => old.regions != regions;
}
