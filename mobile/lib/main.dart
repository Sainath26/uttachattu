import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as image;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'copy.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Uttachathu());
}

class Uttachathu extends StatelessWidget {
  const Uttachathu({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uttachathu',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315742)),
      scaffoldBackgroundColor: Colors.transparent,
    ),
    home: const Scanner(),
  );
}

Uint8List cleanCrop(Uint8List bytes) {
  final decoded = image.decodeImage(bytes);
  if (decoded == null) throw const ScanError('invalid_jpeg');
  final source = image.bakeOrientation(decoded);
  final crop = image.copyCrop(
    source,
    x: source.width ~/ 20,
    y: source.height ~/ 20,
    width: (source.width * .9).ceil(),
    height: (source.height * .9).ceil(),
  );
  final resized = crop.width > 1800 || crop.height > 1800
      ? image.copyResize(
          crop,
          width: crop.width >= crop.height ? 1800 : null,
          height: crop.height > crop.width ? 1800 : null,
        )
      : crop;
  final clean = image.Image(
    width: resized.width,
    height: resized.height,
    numChannels: 3,
  );
  image.compositeImage(clean, resized);
  return image.encodeJpg(clean, quality: 91);
}

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> with WidgetsBindingObserver {
  final api = ScanApi();
  final audio = AudioPlayer();
  final access = TextEditingController();
  CameraController? camera;
  Record? config;
  Record? result;
  Uint8List? crop;
  Uint8List? sourcePhoto;
  String locale = 'en-IN';
  String? id;
  String? token;
  String? problem;
  String? explanation;
  bool busy = false;
  bool slow = false;
  bool opening = false;
  bool taking = false;
  bool cameraDenied = false;
  bool adding = false;
  bool playing = false;
  bool printed = true;
  int generation = 0;
  int cameraGeneration = 0;
  int audioGeneration = 0;

  String tr(String key) => wording(locale, key);
  bool get fixture => config?['fixture'] == true;
  List<Record> rows(String key) =>
      ((result?[key] as List?) ?? []).cast<Record>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    audio.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
    unawaited(settings());
    unawaited(openCamera());
  }

  Future<void> settings() async {
    final prefs = await SharedPreferences.getInstance();
    final language =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final device = '$language-IN';
    final selected = prefs.getString('language') ?? device;
    if (!mounted) return;
    setState(
      () => locale = languages.containsKey(selected) ? selected : 'en-IN',
    );
    await connect();
  }

  Future<void> connect() async {
    try {
      final reply = await api.capabilities();
      if (mounted) {
        setState(() {
          config = reply;
          problem = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => problem = e is ScanError ? e.code : 'unavailable');
      }
    }
  }

  Future<void> openCamera() async {
    if (opening || camera != null || !mounted) return;
    opening = true;
    final attempt = cameraGeneration;
    CameraController? pending;
    try {
      final found = await availableCameras();
      if (!mounted || attempt != cameraGeneration) return;
      pending = CameraController(
        found.firstWhere(
          (entry) => entry.lensDirection == CameraLensDirection.back,
          orElse: () => found.first,
        ),
        ResolutionPreset.high,
        enableAudio: false,
      );
      await pending.initialize();
      if (!mounted || attempt != cameraGeneration) return;
      setState(() {
        camera = pending;
        cameraDenied = false;
      });
      pending = null;
    } catch (_) {
      if (mounted && attempt == cameraGeneration) {
        setState(() => cameraDenied = true);
      }
    } finally {
      opening = false;
      await pending?.dispose();
      if (mounted &&
          attempt != cameraGeneration &&
          crop == null &&
          (result == null || adding) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(openCamera());
      }
    }
  }

  Future<void> releaseCamera() async {
    cameraGeneration++;
    final old = camera;
    camera = null;
    if (old != null) await old.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (crop == null && (result == null || adding)) unawaited(openCamera());
    } else {
      unawaited(releaseCamera());
      unawaited(stop());
    }
  }

  Future<void> capture() async {
    final active = camera;
    if (active == null || taking) return;
    final attempt = generation;
    setState(() => taking = true);
    try {
      final photo = await active.takePicture();
      try {
        final original = await photo.readAsBytes();
        final clipped = await Isolate.run(() => cleanCrop(original));
        if (mounted && generation == attempt) setState(() => crop = clipped);
      } finally {
        await File(photo.path).delete();
      }
      await releaseCamera();
    } catch (_) {
      if (mounted && generation == attempt) {
        setState(() => problem = 'camera_error');
      }
    } finally {
      if (mounted) setState(() => taking = false);
    }
  }

  Future<void> synthetic() async {
    final sample = image.Image(width: 32, height: 32);
    image.fill(sample, color: image.ColorRgb8(232, 244, 225));
    setState(() => crop = image.encodeJpg(sample));
    await releaseCamera();
    await send();
  }

  Future<void> send() async {
    final photo = crop;
    final currentConfig = config;
    if (photo == null || currentConfig == null || busy) return;
    final attempt = ++generation;
    setState(() {
      busy = true;
      slow = false;
      problem = null;
    });
    final timer = Timer(const Duration(seconds: 5), () {
      if (mounted && generation == attempt) setState(() => slow = true);
    });
    try {
      final reply = await api.upload(
        jpeg: photo,
        locale: locale,
        notice: currentConfig['noticeRevision'] as String,
        scanId: adding ? id : null,
        token: adding ? token : null,
        revision: adding ? (result?['revision'] as int?) : null,
      );
      if (!mounted || generation != attempt) {
        if (reply['accessToken'] case final String lateToken) {
          await api.delete(reply['scanId'] as String, lateToken);
        }
        return;
      }
      setState(() {
        id = reply['scanId'] as String;
        token = reply['accessToken'] as String? ?? token;
        sourcePhoto = photo;
        crop = null;
        adding = false;
      });
      await poll(attempt);
    } catch (e) {
      if (mounted && generation == attempt) {
        if (e is ScanError && e.code == 'policy_changed') await connect();
        if (mounted && generation == attempt) {
          setState(() => problem = 'unavailable');
        }
      }
    } finally {
      timer.cancel();
      if (mounted && generation == attempt) setState(() => busy = false);
    }
  }

  Future<void> poll(int attempt) async {
    final ref = id!, secret = token!;
    for (
      var count = 0;
      count < 59 && mounted && generation == attempt;
      count++
    ) {
      final reply = await api.snapshot(ref, secret);
      if (!mounted || generation != attempt) return;
      if (result == null ||
          (reply['revision'] as int) >= (result!['revision'] as int)) {
        setState(() => result = reply);
      }
      if ((reply['pendingSections'] as List).isEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
  }

  Future<void> change(Record update) async {
    final existing = result;
    if (existing == null || busy) return;
    await stop();
    if (!mounted) return;
    final attempt = ++generation;
    setState(() {
      busy = true;
      explanation = null;
      problem = null;
    });
    try {
      final reply = await api.change(
        id!,
        token!,
        config!['noticeRevision'] as String,
        {'revision': existing['revision'], ...update},
      );
      if (!mounted || generation != attempt) return;
      setState(() => result = reply);
      if ((reply['pendingSections'] as List).isNotEmpty) await poll(attempt);
    } catch (_) {
      if (mounted && generation == attempt) {
        setState(() => problem = 'unavailable');
      }
    } finally {
      if (mounted && generation == attempt) setState(() => busy = false);
    }
  }

  Future<void> choose(String next) async {
    if (next == locale || busy) return;
    final old = locale;
    setState(() => locale = next);
    if (result != null) await change({'locale': next});
    if (!mounted) return;
    if (result != null && problem != null) setState(() => locale = old);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('language', locale);
  }

  Record modelRequest(Record parts) => {
    'noticeRevision': config!['noticeRevision'],
    'revision': result!['revision'],
    'locale': locale,
    ...parts,
  };

  Future<void> explain(String fact) async {
    final attempt = generation;
    try {
      final reply = await api.explain(
        id!,
        token!,
        modelRequest({'factId': fact, 'code': '330'}),
      );
      if (mounted && generation == attempt) {
        setState(() => explanation = reply['text'] as String?);
      }
    } catch (_) {
      if (mounted && generation == attempt) {
        setState(() => problem = 'unavailable');
      }
    }
  }

  Future<void> stop() async {
    audioGeneration++;
    await audio.stop();
    if (mounted && playing) setState(() => playing = false);
  }

  Future<void> listen(String section) async {
    await stop();
    final attempt = audioGeneration;
    try {
      final voice = await api.speech(
        id!,
        token!,
        modelRequest({'sectionId': section}),
      );
      if (!mounted || audioGeneration != attempt) return;
      await audio.play(BytesSource(voice, mimeType: 'audio/mpeg'));
      if (mounted && audioGeneration == attempt) setState(() => playing = true);
    } catch (_) {
      if (mounted && audioGeneration == attempt) {
        setState(() => problem = 'unavailable');
      }
    }
  }

  Future<void> reset({bool reopen = true}) async {
    final ref = id, secret = token;
    generation++;
    setState(() {
      id = null;
      token = null;
      result = null;
      crop = null;
      sourcePhoto = null;
      busy = false;
      adding = false;
      printed = true;
      explanation = null;
      problem = null;
    });
    await stop();
    if (ref != null && secret != null) {
      try {
        await api.delete(ref, secret);
      } catch (_) {
        /* The backend expires abandoned scans. */
      }
    }
    if (reopen) await openCamera();
  }

  Future<void> close() async {
    await reset(reopen: false);
    await releaseCamera();
    await SystemNavigator.pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    generation++;
    unawaited(releaseCamera());
    unawaited(audio.dispose());
    api.dispose();
    access.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(close());
    },
    child: Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Container(
              margin: const EdgeInsets.all(14),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white),
                gradient: const LinearGradient(
                  colors: [Color(0xffe9f4db), Color(0xfff8fbf3)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x240d382e),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.document_scanner_outlined),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Uttachathu',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      DropdownButton<String>(
                        value: locale,
                        items: [
                          for (final entry in languages.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) {
                                if (value != null) unawaited(choose(value));
                              },
                      ),
                      IconButton(
                        onPressed: close,
                        tooltip: tr('close'),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (fixture)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(tr('fixtureBadge')),
                    ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (problem != null)
                            Text(
                              tr('error'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (config == null) ...[
                            if (problem == 'access_required')
                              TextField(
                                controller: access,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: tr('access'),
                                ),
                              ),
                            OutlinedButton(
                              onPressed: () {
                                api.accessKey = access.text.trim();
                                unawaited(connect());
                              },
                              child: Text(tr('connect')),
                            ),
                          ],
                          if (crop != null || busy && result == null)
                            review()
                          else if (result != null && !adding)
                            results()
                          else
                            viewfinder(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget viewfinder() {
    final active = camera;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('capture'), style: Theme.of(context).textTheme.titleLarge),
        Text(tr('guide')),
        const SizedBox(height: 12),
        if (active != null && active.value.isInitialized)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: .9,
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: active.value.previewSize!.height,
                  height: active.value.previewSize!.width,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CameraPreview(active),
                      const FractionallySizedBox(
                        widthFactor: .9,
                        heightFactor: .9,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.fromBorderSide(
                              BorderSide(color: Colors.white, width: 3),
                            ),
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else if (cameraDenied)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr('cameraError')),
          ),
        const SizedBox(height: 8),
        if (active != null)
          Align(
            child: FilledButton.icon(
              onPressed: taking ? null : capture,
              icon: const Icon(Icons.camera_alt_outlined),
              label: Text(tr('captureAction')),
            ),
          )
        else if (cameraDenied)
          OutlinedButton(onPressed: openCamera, child: Text(tr('retake'))),
        if (fixture && !adding)
          OutlinedButton(onPressed: synthetic, child: Text(tr('fixture'))),
        if (adding)
          TextButton(
            onPressed: () {
              setState(() => adding = false);
              unawaited(releaseCamera());
            },
            child: Text(tr('close')),
          ),
      ],
    );
  }

  Widget review() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (crop case final bytes?)
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.memory(bytes, height: 235, fit: BoxFit.contain),
        ),
      const SizedBox(height: 8),
      if (busy) ...[
        const LinearProgressIndicator(),
        Text(tr(slow ? 'waiting' : 'reading')),
      ] else ...[
        if (config case final current?) Text(current['photoNotice'] as String),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: config == null ? null : send,
              child: Text(tr('send')),
            ),
            OutlinedButton(
              onPressed: () {
                setState(() => crop = null);
                unawaited(openCamera());
              },
              child: Text(tr('retake')),
            ),
          ],
        ),
      ],
    ],
  );

  Widget results() {
    final sections = rows('localizedSections');
    final nutrients = rows('nutrients');
    final totals = rows('derived');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) ...[
          const LinearProgressIndicator(),
          Text(
            tr(result?['state'] == 'translating' ? 'translating' : 'reading'),
          ),
        ],
        for (final section in sections) ...[
          const SizedBox(height: 10),
          Text(
            tr(section['kind'] as String),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(section['text'] as String),
          if (section['kind'] == 'ingredients' &&
              (section['original'] as String).contains(RegExp(r'\b330\b')))
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                label: const Text('INS 330'),
                onPressed: busy ? null : () => explain(section['id'] as String),
              ),
            ),
          if (section['playback'] == true)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: playing
                    ? stop
                    : () => listen(section['id'] as String),
                icon: Icon(playing ? Icons.stop : Icons.volume_up_outlined),
                label: Text(tr(playing ? 'stop' : 'listen')),
              ),
            ),
        ],
        if (sections.every((row) => row['kind'] != 'declaration'))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('unknown')),
          ),
        if (explanation case final value?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('description')),
            subtitle: Text('$value\nFAO / WHO Codex'),
          ),
        const SizedBox(height: 12),
        Text(tr('nutrition'), style: Theme.of(context).textTheme.titleLarge),
        if (nutrients.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(tr('printed')),
                selected: printed,
                onSelected: busy
                    ? null
                    : (_) {
                        unawaited(stop());
                        setState(() => printed = true);
                      },
              ),
              for (final pack in rows('packs'))
                ChoiceChip(
                  label: Text(
                    [
                      tr('whole'),
                      '·',
                      pack['quantity'],
                      pack['unit'],
                    ].join(' '),
                  ),
                  selected:
                      !printed &&
                      totals.any(
                        (line) =>
                            line['quantity'] == pack['quantity'] &&
                            line['quantityUnit'] == pack['unit'],
                      ),
                  onSelected: busy
                      ? null
                      : (_) async {
                          await change({
                            'quantity': pack['quantity'],
                            'unit': pack['unit'],
                          });
                          if (mounted && problem == null) {
                            setState(() => printed = false);
                          }
                        },
                ),
            ],
          ),
        for (final fact in nutrients)
          nutrient(
            fact,
            printed
                ? null
                : totals.where((line) => line['id'] == fact['id']).firstOrNull,
          ),
        if (rows('issues').isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(tr('partial')),
          ),
        for (final group in (result?['conflicts'] as List? ?? [])) ...[
          Text(tr('conflict')),
          for (final fact in (group as List).cast<Record>())
            OutlinedButton(
              onPressed: busy ? null : () => change({'evidenceId': fact['id']}),
              child: Text(fact['original'] as String),
            ),
        ],
        ExpansionTile(
          title: Text(tr('original')),
          tilePadding: EdgeInsets.zero,
          children: [
            if (sourcePhoto case final bytes?) Image.memory(bytes, height: 180),
            for (final record in rows('facts'))
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(record['original'] as String),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: busy
                  ? null
                  : () {
                      unawaited(stop());
                      setState(() => adding = true);
                      unawaited(openCamera());
                    },
              child: Text(tr('add')),
            ),
            OutlinedButton(onPressed: reset, child: Text(tr('new'))),
          ],
        ),
      ],
    );
  }

  Widget nutrient(Record fact, Record? total) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(tr(fact['nutrientId'] as String)),
    subtitle: Text(
      [
        tr(total == null ? 'printed' : 'calculated'),
        '·',
        total?['quantity'] ?? fact['basisQuantity'],
        total?['quantityUnit'] ?? fact['basisUnit'],
      ].join(' '),
    ),
    trailing: Text(
      [total?['displayAmount'] ?? fact['amount'], fact['unit']].join(' '),
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );
}
