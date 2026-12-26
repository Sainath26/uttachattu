import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'ask.dart';
import 'copy.dart';
import 'mic.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Uttachathu());
}

class Uttachathu extends StatelessWidget {
  const Uttachathu({super.key, this.api, this.mic});
  final ScanApi? api;
  final Mic? mic;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uttachathu',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315742)),
      scaffoldBackgroundColor: Colors.transparent,
    ),
    home: Scanner(api: api, mic: mic),
  );
}

/// Longest side of an uploaded photo. Small print needs the detail.
const longSide = 2400;

/// Try the sharpest useful size first. A bigger preset than this only adds
/// decoding time, because the photo is reduced to [longSide] anyway.
const captureSizes = [
  ResolutionPreset.ultraHigh,
  ResolutionPreset.veryHigh,
  ResolutionPreset.high,
];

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
  final resized = crop.width > longSide || crop.height > longSide
      ? image.copyResize(
          crop,
          width: crop.width >= crop.height ? longSide : null,
          height: crop.height > crop.width ? longSide : null,
          interpolation: image.Interpolation.average,
        )
      : crop;
  final clean = image.Image(
    width: resized.width,
    height: resized.height,
    numChannels: 3,
  );
  image.compositeImage(clean, resized);
  for (final quality in [91, 80, 65]) {
    final jpeg = image.encodeJpg(clean, quality: quality);
    if (jpeg.length <= 5 * 1024 * 1024) return jpeg;
  }
  throw const ScanError('image_too_large');
}

/// Keep this outside the screen's class. A closure made inside it can carry the
/// whole screen along, and an isolate refuses to accept that.
Future<Uint8List> cropInBackground(Uint8List photo) =>
    Isolate.run(() => cleanCrop(photo));

class Scanner extends StatefulWidget {
  const Scanner({super.key, this.api, this.mic});
  final ScanApi? api;
  final Mic? mic;
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> with WidgetsBindingObserver {
  late final api = widget.api ?? ScanApi();
  late final mic = widget.mic ?? PhoneMic();
  late final asking = Asking(api, mic, scanAccess);
  AudioPlayer? player;
  final askBar = GlobalKey<AskBarState>();
  final newest = GlobalKey();
  int shown = 0;
  final access = TextEditingController();
  CameraController? camera;
  Record? config;
  Record? result;
  Uint8List? crop;
  final Map<String, Uint8List> photos = {};
  String locale = 'en-IN';
  String? id;
  String? token;
  String? problem;
  Record? explanation;
  bool busy = false;
  bool slow = false;
  bool opening = false;
  bool taking = false;
  bool cameraDenied = false;
  bool adding = false;
  String? playing;
  String? loading;
  bool torch = false;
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
    asking.addListener(followAnswers);
    unawaited(settings());
    unawaited(openCamera());
  }

  /// Null while the scan cannot be asked about.
  ScanAccess? scanAccess() {
    final ready = ['ready', 'partial'].contains(result?['state']);
    if (id == null || token == null || config == null || !ready || busy) {
      return null;
    }
    return (id: id!, token: token!, base: modelRequest({}));
  }

  void followAnswers() {
    if (!mounted) return;
    final more = asking.exchanges.length > shown;
    setState(() => shown = asking.exchanges.length);
    if (!more) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (newest.currentContext case final spot?) {
        unawaited(
          Scrollable.ensureVisible(
            spot,
            duration: MediaQuery.disableAnimationsOf(spot)
                ? Duration.zero
                : const Duration(milliseconds: 300),
          ),
        );
      }
    });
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
      final lens = found.firstWhere(
        (entry) => entry.lensDirection == CameraLensDirection.back,
        orElse: () => found.first,
      );
      for (final size in captureSizes) {
        pending = CameraController(lens, size, enableAudio: false);
        try {
          await pending.initialize();
          break;
        } on CameraException catch (error) {
          final denied = error.code.startsWith('CameraAccess');
          if (denied || size == captureSizes.last) rethrow;
          await pending.dispose();
          pending = null;
        }
        if (!mounted || attempt != cameraGeneration) return;
      }
      if (!mounted || attempt != cameraGeneration) return;
      setState(() {
        camera = pending;
        torch = false;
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
      if (asking.phase == AskPhase.listening) asking.stopWaiting();
    }
  }

  Future<void> toggleTorch() async {
    final active = camera;
    if (active == null) return;
    try {
      await active.setFlashMode(torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => torch = !torch);
    } catch (_) {
      // Some phones have no light.
    }
  }

  Future<void> pickPhoto() async {
    if (taking) return;
    final attempt = generation;
    setState(() {
      taking = true;
      problem = null;
    });
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (photo == null) return;
      try {
        final original = await photo.readAsBytes();
        final clipped = await cropInBackground(original);
        if (mounted && generation == attempt) setState(() => crop = clipped);
      } finally {
        // This is the picker's own cached copy, not the photo in the gallery.
        await File(photo.path).delete();
      }
      await releaseCamera();
    } catch (error) {
      debugPrint('Photo failed: $error');
      if (mounted && generation == attempt) {
        setState(() => problem = 'photo_error');
      }
    } finally {
      if (mounted) setState(() => taking = false);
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
        final clipped = await cropInBackground(original);
        if (mounted && generation == attempt) setState(() => crop = clipped);
      } finally {
        await File(photo.path).delete();
      }
      await releaseCamera();
    } catch (error) {
      debugPrint('Photo failed: $error');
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
      asking.clear();
      if (!mounted || generation != attempt) {
        if (reply['accessToken'] case final String lateToken) {
          await api.delete(reply['scanId'] as String, lateToken);
        }
        return;
      }
      setState(() {
        id = reply['scanId'] as String;
        token = reply['accessToken'] as String? ?? token;
        photos['p${photos.length + 1}'] = photo;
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
    // A new amount keeps earlier answers, as they name their own amount.
    if (!update.containsKey('quantity')) asking.clear();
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

  Future<void> explain(Record item) async {
    final attempt = generation;
    try {
      final reply = await api.explain(
        id!,
        token!,
        modelRequest({'itemId': item['id']}),
      );
      if (mounted && generation == attempt && reply['available'] == true) {
        setState(() => explanation = {...reply, 'name': itemName(item)});
      }
    } catch (_) {
      if (mounted && generation == attempt) {
        setState(() => problem = 'unavailable');
      }
    }
  }

  String itemName(Record item) =>
      (item['translation'] ?? item['text']) as String;

  Future<void> stop() async {
    audioGeneration++;
    if (mounted && loading != null) setState(() => loading = null);
    if (player == null) return;
    await player!.stop();
    if (mounted && playing != null) setState(() => playing = null);
  }

  /// Read something aloud, or stop if it is already playing.
  ///
  /// The audio takes a few seconds to arrive. Another tap while it loads is
  /// ignored, because starting again would delay it and pay for it twice.
  Future<void> listen(String key, Record part) async {
    if (loading == key) return;
    final same = playing == key;
    final stopped = stop();
    if (same) return stopped;
    final attempt = audioGeneration;
    setState(() => loading = key);
    try {
      await stopped;
      final voice = await api.speech(id!, token!, modelRequest(part));
      if (!mounted || audioGeneration != attempt) return;
      if (player == null) {
        player = AudioPlayer();
        player!.onPlayerComplete.listen((_) {
          if (mounted) setState(() => playing = null);
        });
      }
      await player!.play(BytesSource(voice, mimeType: 'audio/mpeg'));
      if (mounted && audioGeneration == attempt) {
        setState(() {
          loading = null;
          playing = key;
        });
      }
    } catch (_) {
      if (mounted && audioGeneration == attempt) {
        setState(() {
          loading = null;
          problem = 'unavailable';
        });
      }
    }
  }

  Widget listenButton(String key, Record part) => ListenButton(
    locale: locale,
    loading: loading == key,
    playing: playing == key,
    onPressed: () => listen(key, part),
  );

  void showProof(List<String> factIds) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ProofSheet(
        locale: locale,
        photos: photos,
        facts: [
          for (final fact in rows('facts'))
            if (factIds.contains(fact['id'])) fact,
        ],
      ),
    ),
  );

  Future<void> reset({bool reopen = true}) async {
    final ref = id, secret = token;
    generation++;
    setState(() {
      id = null;
      token = null;
      result = null;
      crop = null;
      photos.clear();
      busy = false;
      adding = false;
      printed = true;
      explanation = null;
      problem = null;
    });
    asking.clear(everyone: true);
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
    asking
      ..removeListener(followAnswers)
      ..dispose();
    mic.dispose();
    unawaited(player?.dispose());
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
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Uttachathu',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        enabled: !busy,
                        initialValue: locale,
                        tooltip: languages[locale],
                        onSelected: (value) => unawaited(choose(value)),
                        itemBuilder: (_) => [
                          for (final entry in languages.entries)
                            PopupMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 48,
                            minWidth: 48,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.translate, size: 20),
                              // The name does not fit beside the title in very large text.
                              if (MediaQuery.textScalerOf(context).scale(10) <
                                  14) ...[
                                const SizedBox(width: 6),
                                Text(languages[locale]!),
                              ],
                            ],
                          ),
                        ),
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
                  if (canAsk)
                    AskBar(
                      key: askBar,
                      asking: asking,
                      locale: locale,
                      suggestions: ((result?['suggestions'] as List?) ?? [])
                          .cast<String>(),
                      canType: offers('questionLocales'),
                      canSpeak: offers('voiceLocales'),
                      questionNotice: config?['questionNotice'] as String?,
                      voiceNotice: config?['voiceNotice'] as String?,
                      onStart: () => unawaited(stop()),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  bool offers(String list) => ((config?[list] as List?) ?? []).contains(locale);

  bool get canAsk =>
      crop == null &&
      !adding &&
      !busy &&
      ['ready', 'partial'].contains(result?['state']);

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: tr(torch ? 'torchOff' : 'torchOn'),
                onPressed: taking ? null : toggleTorch,
                icon: Icon(torch ? Icons.flash_on : Icons.flash_off),
              ),
              Flexible(
                child: FilledButton.icon(
                  onPressed: taking ? null : capture,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(tr('captureAction')),
                ),
              ),
              IconButton(
                tooltip: tr('gallery'),
                onPressed: taking ? null : pickPhoto,
                icon: const Icon(Icons.photo_library_outlined),
              ),
            ],
          )
        else if (cameraDenied) ...[
          OutlinedButton(onPressed: openCamera, child: Text(tr('tryAgain'))),
          OutlinedButton(
            onPressed: taking ? null : pickPhoto,
            child: Text(tr('gallery')),
          ),
        ],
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
    final nutrients = mainRows(rows('nutrients'));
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
          if ((section['untranslated'] as List? ?? []).isNotEmpty)
            Text(
              tr('englishKept'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (section['kind'] == 'ingredients')
            Wrap(
              spacing: 8,
              children: [
                for (final item in rows('ingredientItems'))
                  if (item['explained'] == true &&
                      item['factId'] == section['id'])
                    ActionChip(
                      label: Text(itemName(item)),
                      onPressed: busy ? null : () => explain(item),
                    ),
              ],
            ),
          if (section['playback'] == true)
            listenButton(section['id'] as String, {'sectionId': section['id']}),
        ],
        if (sections.every((row) => row['kind'] != 'declaration'))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('unknown')),
          ),
        if (explanation case final value?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(value['name'] as String),
            subtitle: Text(
              [
                value['text'],
                if (value['draft'] == true) tr('draft'),
                '${tr('sources')}: ${(value['references'] as List).map((r) => (r as Record)['title']).toSet().join(', ')}',
              ].join('\n'),
            ),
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
        if (nutrients.isNotEmpty && offers('speechLocales'))
          listenButton('nutrition', {
            'sectionId': 'nutrition',
            if (!printed && totals.isNotEmpty) ...{
              'quantity': totals.first['quantity'],
              'unit': totals.first['quantityUnit'],
            },
          }),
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
            for (final photo in photos.values) Image.memory(photo, height: 180),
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
        for (final (index, exchange) in asking.exchanges.indexed)
          KeyedSubtree(
            key: index == asking.exchanges.length - 1 ? newest : null,
            child: AnswerCard(
              exchange: exchange,
              locale: locale,
              newest: index == asking.exchanges.length - 1,
              loading: loading == exchange.answer['answerId'],
              playing: playing == exchange.answer['answerId'],
              onEdit: () => askBar.currentState?.edit(exchange.question),
              onProof: showProof,
              onListen: () => listen(exchange.answer['answerId'] as String, {
                'answerId': exchange.answer['answerId'],
              }),
            ),
          ),
        if (asking.pending case final question?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    question,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: tr('editQuestion'),
                  onPressed: () => askBar.currentState?.edit(question),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget nutrient(Record fact, Record? total) {
    final serving = total == null && fact['basisKind'] == 'serve';
    final mark = switch (fact['comparison']) {
      'lessThan' => '<',
      'atMost' => '≤',
      _ => '',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(tr(fact['nutrientId'] as String)),
      subtitle: Text(
        [
          tr(total == null ? 'printed' : 'calculated'),
          '·',
          if (serving) tr('serving'),
          ?(total?['quantity'] ?? fact['basisQuantity']),
          ?(total?['quantityUnit'] ?? fact['basisUnit']),
        ].join(' '),
      ),
      trailing: Text(
        [
          total?['displayAmount'] ?? '$mark${fact['amount']}',
          fact['unit'],
        ].join(' '),
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

/// One row per nutrient. Per 100 g or ml is shown when printed, and the
/// serving column stays under the original label.
List<Record> mainRows(List<Record> facts) {
  final chosen = <String, Record>{};
  int rank(Record fact) =>
      (fact['basisKind'] == 'serve' ? 2 : 0) + (fact['unit'] == 'kJ' ? 1 : 0);
  for (final fact in facts) {
    final key = fact['nutrientId'] as String;
    final current = chosen[key];
    if (current == null || rank(fact) < rank(current)) chosen[key] = fact;
  }
  return chosen.values.toList();
}
