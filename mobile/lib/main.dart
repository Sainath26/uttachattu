import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'ask.dart';
import 'blur.dart';
import 'copy.dart';
import 'haptics.dart';
import 'look.dart';
import 'mic.dart';
import 'portion.dart';
import 'profiles.dart';
import 'quick.dart';
import 'reminders.dart';
import 'share.dart';
import 'voice.dart';

/// Android passes "quick" when the scanner is opened as a small panel.
void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Haptics.prepare());
  runApp(Uttachathu(quick: args.contains('quick')));
}

class Uttachathu extends StatelessWidget {
  const Uttachathu({
    super.key,
    this.api,
    this.mic,
    this.voice,
    this.quick = false,
  });
  final ScanApi? api;
  final Mic? mic;
  final Voice? voice;

  /// A panel over the app behind, showing only the key facts at first.
  final bool quick;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uttachathu',
    debugShowCheckedModeBanner: false,
    theme: appTheme,
    home: Scanner(api: api, mic: mic, voice: voice, quick: quick),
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

/// A photo ready to send. [edge] is how soft its print is, where 0 means that
/// too little print was found to tell, and [light] its average light.
typedef Photo = ({Uint8List jpeg, double edge, double light});

/// The photo with the sharpest print. One without any print never wins against
/// one that has some.
Photo sharpest(List<Photo> photos) => photos.reduce((best, next) {
  if (next.edge == 0) return best;
  return best.edge == 0 || next.edge < best.edge ? next : best;
});

Uint8List cleanCrop(Uint8List bytes) => preparePhoto(bytes).jpeg;

Photo preparePhoto(Uint8List bytes) {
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
  final edge = edgeWidth(clean), light = lightIn(clean);
  for (final quality in [91, 80, 65]) {
    final jpeg = image.encodeJpg(clean, quality: quality);
    if (jpeg.length <= 5 * 1024 * 1024) {
      return (jpeg: jpeg, edge: edge, light: light);
    }
  }
  throw const ScanError('image_too_large');
}

/// Keep this outside the screen's class. A closure made inside it can carry the
/// whole screen along, and an isolate refuses to accept that.
Future<Photo> cropInBackground(Uint8List photo) =>
    Isolate.run(() => preparePhoto(photo));

class Scanner extends StatefulWidget {
  const Scanner({
    super.key,
    this.api,
    this.mic,
    this.voice,
    this.quick = false,
  });
  final ScanApi? api;
  final Mic? mic;
  final Voice? voice;
  final bool quick;
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> with WidgetsBindingObserver {
  late final api = widget.api ?? ScanApi();
  late final mic = widget.mic ?? PhoneMic();
  late final asking = Asking(api, mic, scanAccess);
  late final voice = widget.voice ?? PhoneVoice();
  final askBar = GlobalKey<AskBarState>();
  final newest = GlobalKey();
  int shown = 0;
  final access = TextEditingController();
  CameraController? camera;
  Record? config;
  Record? result;
  Uint8List? crop;
  bool unclear = false; // the photo waiting to be sent looks blurred or dark
  final Map<String, Uint8List> photos = {};
  String locale = 'en-IN';
  String? id;
  String? token;
  String? problem;
  bool triedCode = false;
  bool guided = true; // whether this phone has already shown how to scan
  String? agreed; // the version of the notices this phone has agreed to
  bool codeShown = false;
  bool busy = false;
  bool slow = false;
  bool starting = false; // the server is taking a while to wake up
  bool opening = false;
  bool taking = false;
  bool cameraDenied = false;
  bool adding = false;
  bool connecting = false;
  bool dark = false; // the photo was taken in too little light
  bool lightNext = false; // open the camera with its light on
  bool whole = false; // whether the small panel shows the whole result
  List<Person> people = [];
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
    setState(() {
      shown = asking.exchanges.length;
      if (asking.problem == 'expired') problem = 'expired';
    });
    unawaited(loadPeople()); // a profile may have been added or changed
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

  Future<void> loadPeople() async {
    final saved = await People.load();
    if (mounted) setState(() => people = saved);
  }

  Future<void> settings() async {
    final prefs = await SharedPreferences.getInstance();
    final language =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final device = '$language-IN';
    final selected = prefs.getString('language') ?? device;
    if (!mounted) return;
    guided = prefs.getBool('guided') ?? false;
    agreed = prefs.getString('agreed');
    setState(
      () => locale = languages.containsKey(selected) ? selected : 'en-IN',
    );
    unawaited(loadPeople());
    await connect();
  }

  /// Waits for the server, which the host stops when nobody has used it for a
  /// while. Waking it takes up to a minute, so a slow start is not an error.
  Future<Record> reachServer() async {
    final hint = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => starting = true);
    });
    try {
      for (var left = 6; ; left--) {
        try {
          return await api.capabilities();
        } catch (error) {
          if (!stillStarting(error) || left == 1 || !mounted) rethrow;
        }
        if (mounted) setState(() => starting = true);
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    } finally {
      hint.cancel();
      if (mounted) setState(() => starting = false);
    }
  }

  Future<void> connect() async {
    if (connecting) return;
    connecting = true;
    try {
      final reply = await reachServer();
      if (mounted) {
        setState(() {
          config = reply;
          problem = null;
        });
        if (!guided && atCamera) unawaited(showGuide());
      }
    } catch (e) {
      if (mounted) {
        setState(() => problem = e is ScanError ? e.code : 'unavailable');
      }
    } finally {
      connecting = false;
    }
  }

  /// How to take the first photo. Shown once, and again from the help button.
  Future<void> showGuide() async {
    guided = true;
    final shown = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScanGuide(
        locale: locale,
        onAgreed: hasAgreed ? () => unawaited(showNotices()) : null,
        reminders: Reminders.all(),
        onReminders: () => unawaited(showReminders()),
        onQuick: () => unawaited(
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => QuickAccessSheet(locale: locale),
          ),
        ),
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('guided', true);
    await shown;
  }

  Future<void> showReminders() async {
    final saved = await Reminders.all();
    if (!mounted || saved.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReminderList(locale: locale, saved: saved),
    );
  }

  bool get hasAgreed =>
      config != null && agreed == config!['noticeRevision'] as String;

  Future<bool?> showNotices() => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        AgreeSheet(locale: locale, notices: config!, done: hasAgreed),
  );

  /// Asked once, before anything is sent, and again only if the notices change.
  Future<bool> agree() async {
    if (hasAgreed) return true;
    final version = config!['noticeRevision'] as String;
    if (await showNotices() != true) return false;
    agreed = version;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('agreed', version);
    return true;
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
      if (lightNext) unawaited(toggleTorch());
      lightNext = false;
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
      Haptics.stopScanning();
      unawaited(releaseCamera());
      unawaited(stop());
      if (asking.phase == AskPhase.listening) asking.stopWaiting();
    }
  }

  final preview = GlobalKey();

  /// Focuses and sets the light for the place that was tapped.
  Future<void> focus(TapDownDetails tap) async {
    final active = camera, size = preview.currentContext?.size;
    if (active == null || size == null || taking) return;
    final place = Offset(
      (tap.localPosition.dx / size.width).clamp(0, 1),
      (tap.localPosition.dy / size.height).clamp(0, 1),
    );
    try {
      await active.setFocusPoint(place);
      await active.setExposurePoint(place);
    } catch (_) {
      // Some phones choose for themselves.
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

  void keep(Photo photo) => setState(() {
    crop = photo.jpeg;
    dark = photo.light < dimLimit;
    unclear = photo.edge > blurLimit || photo.light < darkLimit;
  });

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
        final ready = await cropInBackground(original);
        if (mounted && generation == attempt) keep(ready);
      } finally {
        // This is the picker's own cached copy, not the photo in the gallery.
        await File(photo.path).delete();
      }
      await releaseCamera();
    } catch (error) {
      debugPrint('Photo failed: $error');
      if (mounted && generation == attempt) {
        Haptics.scanFailed();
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
      // Two photos in a row, because a hand rarely shakes the same way twice.
      final files = [await active.takePicture()];
      try {
        try {
          files.add(await active.takePicture());
        } catch (_) {
          // One is enough.
        }
        Haptics.photoTaken(); // both are taken, so the pack can move
        final ready = sharpest(
          await Future.wait([
            for (final file in files) file.readAsBytes().then(cropInBackground),
          ]),
        );
        if (mounted && generation == attempt) keep(ready);
      } finally {
        for (final file in files) {
          await File(file.path).delete();
        }
      }
      await releaseCamera();
    } catch (error) {
      debugPrint('Photo failed: $error');
      if (mounted && generation == attempt) {
        Haptics.scanFailed();
        setState(() => problem = 'camera_error');
      }
    } finally {
      if (mounted) setState(() => taking = false);
    }
    // One tap is enough in the small panel, once the shopper has agreed. The
    // button then says Scan. A blurred photo still waits for a decision.
    if (mounted && generation == attempt && oneTap && !unclear) await send();
  }

  bool get oneTap => widget.quick && hasAgreed;

  /// The photo stays on screen until the server has read its text.
  bool get beingRead => busy && result?['state'] == 'reading';

  Future<void> synthetic() async {
    final sample = image.Image(width: 32, height: 32);
    image.fill(sample, color: image.ColorRgb8(232, 244, 225));
    keep((jpeg: image.encodeJpg(sample), edge: 0, light: 255));
    await releaseCamera();
    await send();
  }

  Future<void> send() async {
    final photo = crop;
    final currentConfig = config;
    if (photo == null || currentConfig == null || busy) return;
    if (!await agree() || !mounted || crop != photo || busy) return;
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
      final last = api.lastReply;
      if (last == null || DateTime.now().difference(last).inMinutes >= 10) {
        // The server may have stopped since. The photo is sent once it is up.
        await reachServer();
        if (!mounted || generation != attempt) return;
      }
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
      if (mounted && generation == attempt && rows('pendingSections').isEmpty) {
        result?['state'] == 'failed'
            ? Haptics.scanFailed()
            : Haptics.resultReady();
      }
    } catch (e) {
      if (mounted && generation == attempt) {
        if (e is ScanError && e.code == 'policy_changed') await connect();
        if (mounted && generation == attempt) {
          Haptics.scanFailed();
          setState(() => problem = failure(e));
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
      count < 90 && mounted && generation == attempt;
      count++
    ) {
      final reply = await api.snapshot(ref, secret);
      if (!mounted || generation != attempt) return;
      if (result == null ||
          (reply['revision'] as int) >= (result!['revision'] as int)) {
        // Felt once, when the text is back and is still to be translated.
        final read = reply['state'] == 'translating';
        if (busy && read && result?['state'] != 'translating') {
          Haptics.labelRead();
        }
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
    } catch (error) {
      if (mounted && generation == attempt) {
        setState(() => problem = failure(error));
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
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => ExplanationSheet(
            locale: locale,
            name: itemName(item),
            explanation: reply,
          ),
        );
      }
    } catch (error) {
      if (mounted && generation == attempt) {
        setState(() => problem = failure(error));
      }
    }
  }

  String itemName(Record item) =>
      (item['translation'] ?? item['text']) as String;

  Future<void> stop() async {
    audioGeneration++;
    if (mounted && loading != null) setState(() => loading = null);
    await voice.stop();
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
      final audio = await api.speech(id!, token!, modelRequest(part));
      if (!mounted || audioGeneration != attempt) return;
      await play(key, audio, attempt);
      if (mounted && audioGeneration == attempt) {
        setState(() => playing = null);
      }
    } catch (error) {
      if (mounted && audioGeneration == attempt) {
        setState(() {
          loading = null;
          problem = failure(error);
        });
      }
    }
  }

  /// Completes when the audio has ended or was stopped.
  Future<void> play(String key, Uint8List audio, int attempt) => voice.play(
    audio,
    onStart: () {
      if (mounted && audioGeneration == attempt) {
        setState(() {
          loading = null;
          playing = key;
        });
      }
    },
  );

  /// The key facts in the order they are read. Null stands for a part that is
  /// on screen but cannot be spoken, such as one kept in English.
  List<Record?> get keyFacts {
    final all = rows('localizedSections');
    Iterable<Record?> parts(String kind) => all
        .where((row) => row['kind'] == kind && !isMissing(row))
        .map(
          (row) => row['playback'] == true ? {'sectionId': row['id']} : null,
        );
    final packs = rows('packs');
    return [
      if (parts('declaration').isEmpty)
        {'sectionId': 'allergens_unclear'}
      else
        ...parts('declaration'),
      if (rows('nutrients').isNotEmpty)
        {
          'sectionId': 'nutrition',
          if (packs.length == 1 && rows('packTotals').isNotEmpty) ...{
            'quantity': packs.single['quantity'],
            'unit': packs.single['unit'],
          },
        },
      ...parts('date'),
      ...parts('diet'),
      ...parts('ingredients'),
      ...parts('details'),
    ];
  }

  static bool isMissing(Record row) =>
      const {'date_missing', 'diet_missing'}.contains(row['id']);

  /// Reads every key fact in turn, or stops. Each part is fetched while the one
  /// before it plays, so that there is no long gap.
  ///
  /// A part that fails is passed over, and the screen says so at the end. A
  /// listener must not take a skipped allergen statement for "none".
  Future<void> readAll() async {
    const key = 'all';
    if (loading == key || playing == key) return stop();
    final stopped = stop();
    final attempt = audioGeneration;
    bool current() => mounted && audioGeneration == attempt;
    setState(() {
      loading = key;
      problem = null;
    });
    var skipped = false;
    Future<Uint8List?> fetch(Record? part) async {
      if (part == null) return null;
      try {
        return await api.speech(id!, token!, modelRequest(part));
      } on ScanError catch (error) {
        if (error.code == 'speech_unavailable') return null;
        rethrow;
      }
    }

    try {
      await stopped;
      if (!current()) return;
      final parts = keyFacts;
      var next = fetch(parts.first);
      for (var i = 0; i < parts.length; i++) {
        final audio = await next;
        if (!current()) return;
        if (i + 1 < parts.length) next = fetch(parts[i + 1])..ignore();
        if (audio == null) {
          skipped = true;
          continue;
        }
        await play(key, audio, attempt);
        if (!current()) return;
      }
      if (skipped) setState(() => problem = 'partSkipped');
    } catch (error) {
      if (current()) setState(() => problem = failure(error));
    } finally {
      if (current()) {
        setState(() {
          loading = null;
          playing = null;
        });
      }
    }
  }

  Future<void> remind(DateTime until) async {
    final saved = await showModalBottomSheet<Reminder>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReminderSheet(locale: locale, until: until),
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('remindSet').replaceAll('{date}', shortDate(saved.at)),
        ),
      ),
    );
  }

  /// Label facts only. A family profile or a question is never in the picture.
  void shareResult() {
    unawaited(stop());
    final sugar = packSugar;
    final all = rows('localizedSections');
    final kinds = ['declaration', 'date', 'diet', 'ingredients', 'details'];
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ShareSheet(
          locale: locale,
          headline: sugar == null
              ? null
              : (
                  title: tr(sugar['nutrientId'] as String),
                  amount: '${sugar['displayAmount']} ${sugar['unit']}',
                  basis:
                      '${tr('thisPack')} · ${sugar['quantity']} ${sugar['quantityUnit']}'
                      '${packGuessed ? '\n${tr('packGuessed')}' : ''}',
                ),
          lines: [
            if (all.every((row) => row['kind'] != 'declaration'))
              (title: tr('declaration'), text: tr('unknown'), highlight: true),
            for (final kind in kinds)
              for (final row in all)
                if (row['kind'] == kind && !isMissing(row))
                  (
                    title: tr(kind),
                    text: row['text'] as String,
                    highlight: kind == 'declaration',
                  ),
            if (rows('issues').isNotEmpty)
              (title: tr('original'), text: tr('partial'), highlight: true),
          ],
        ),
      ),
    );
  }

  Widget listenIcon(String key, Record part) => ListenButton(
    locale: locale,
    compact: true,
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
      whole = false;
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
    voice.dispose();
    api.dispose();
    access.dispose();
    super.dispose();
  }

  /// Android's back gesture goes one step back, and leaves only from the start.
  void back() {
    if (crop != null && !busy) {
      retake();
    } else if (adding && !busy) {
      stopAdding();
    } else if (whole && !busy) {
      setState(() => whole = false);
    } else if (busy || result != null) {
      unawaited(reset());
    } else {
      unawaited(close());
    }
  }

  void retake({bool light = false}) {
    lightNext = light;
    setState(() {
      crop = null;
      problem = null;
    });
    unawaited(openCamera());
  }

  void stopAdding() {
    setState(() {
      adding = false;
      problem = null;
    });
    unawaited(releaseCamera());
  }

  @override
  Widget build(BuildContext context) {
    final offline = config == null && problem != null;
    final staged =
        !offline && (atCamera || crop != null || result == null || beingRead);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarIconBrightness: widget.quick ? Brightness.light : null,
          systemNavigationBarColor: staged
              ? night
              : canAsk
              ? Colors.white
              : paper,
          systemNavigationBarIconBrightness: staged
              ? Brightness.light
              : Brightness.dark,
        ),
        child: widget.quick
            ? Scaffold(
                backgroundColor: Colors.transparent,
                body: panel(staged: staged, offline: offline),
              )
            : Scaffold(
                body: Column(
                  children: [
                    ColoredBox(
                      color: mango,
                      child: SafeArea(bottom: false, child: centred(header())),
                    ),
                    const PacketEdge(),
                    Expanded(
                      child: staged ? cameraPage() : resultPage(offline),
                    ),
                    if (canAsk) askArea(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget cameraPage() => Theme(
    data: stageTheme,
    child: ColoredBox(
      color: night,
      child: SafeArea(
        top: false,
        child: centred(
          Column(
            children: [
              const SizedBox(height: 14),
              ?failureNotice(),
              if (starting && !busy) startingNotice(),
              Expanded(child: atCamera && !busy ? viewfinder() : review()),
            ],
          ),
        ),
      ),
    ),
  );

  Widget resultPage(bool offline) => SafeArea(
    top: false,
    bottom: !canAsk,
    child: centred(
      Column(
        children: [
          const SizedBox(height: 14),
          if (!offline) ?failureNotice(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: offline ? connection() : results(),
            ),
          ),
        ],
      ),
    ),
  );

  /// Readings that disagree, or a label with nothing on it, need a decision
  /// that only the whole result offers.
  bool get needsWhole =>
      whole || nothingFound || (result?['conflicts'] as List? ?? []).isNotEmpty;

  /// The small panel. The app behind stays visible above it, and a tap there
  /// closes it.
  Widget panel({required bool staged, required bool offline}) {
    final brief = !staged && !offline && !needsWhole;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              label: tr('close'),
              button: true,
              child: GestureDetector(
                onTap: close,
                child: const ColoredBox(color: Color(0x59000000)),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SlideUp(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 560,
                  maxHeight: staged || brief
                      ? box.maxHeight * .84
                      : box.maxHeight - MediaQuery.paddingOf(context).top - 8,
                ),
                child: Material(
                  color: staged ? night : paper,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  child: Column(
                    mainAxisSize: brief ? MainAxisSize.min : MainAxisSize.max,
                    children: [
                      panelHeader(brief: brief),
                      const PacketEdge(),
                      if (brief)
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                            child: SafeArea(
                              top: false,
                              bottom: !canAsk,
                              child: keyFactsCard(),
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: staged ? cameraPage() : resultPage(offline),
                        ),
                      if (canAsk) askArea(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A handle and three small buttons. Dragging down closes the panel, and
  /// dragging up shows the whole result.
  Widget panelHeader({required bool brief}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (drag) {
        final speed = drag.primaryVelocity ?? 0;
        if (speed > 300) {
          whole ? setState(() => whole = false) : unawaited(close());
        } else if (speed < -300 && brief) {
          setState(() => whole = true);
        }
      },
      child: Container(
        color: mango,
        padding: const EdgeInsets.fromLTRB(20, 8, 6, 0),
        child: Column(
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x5515211c),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    fixture
                        ? 'Uttachathu · ${tr('fixtureBadge')}'
                        : 'Uttachathu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(color: ink),
                  ),
                ),
                PopupMenuButton<String>(
                  enabled: !busy,
                  initialValue: locale,
                  tooltip: languages[locale],
                  icon: Icon(Icons.translate, size: 22, color: ink),
                  onSelected: (value) => unawaited(choose(value)),
                  itemBuilder: (_) => languageItems,
                ),
                IconButton(
                  onPressed: close,
                  tooltip: tr('close'),
                  color: ink,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<PopupMenuEntry<String>> get languageItems => [
    for (final entry in languages.entries)
      PopupMenuItem(value: entry.key, child: Text(entry.value)),
  ];

  /// What most people want to know, small enough to take in at once.
  Widget keyFactsCard() {
    final text = Theme.of(context).textTheme;
    final all = rows('localizedSections');
    final settled = rows('pendingSections').isEmpty;
    final pack = packSugar;
    final printedSugar = mainRows(rows('nutrients')).where(isSugar).firstOrNull;
    final sugar = pack ?? printedSugar;
    final stated = all.where((row) => row['kind'] == 'declaration').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: LinearProgressIndicator(
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        if (problem != null) ?failureNotice(),
        if (sugar != null)
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stamp(
                  done: !busy,
                  child: Text(
                    pack == null
                        ? '${printedAmount(sugar)} ${sugar['unit']}'
                        : '${sugar['displayAmount']} ${sugar['unit']}',
                    style: text.displayLarge?.copyWith(
                      fontSize: 60,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                      letterSpacing: -2,
                      color: ink,
                    ),
                  ),
                ),
                Text(
                  tr(sugar['nutrientId'] as String),
                  style: text.titleMedium,
                ),
                Text(
                  pack == null
                      ? basis(sugar, null)
                      : '${tr('thisPack')} · ${sugar['quantity']} ${sugar['quantityUnit']}',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        if (packGuessed) Text(tr('packGuessed'), style: text.bodySmall),
        const SizedBox(height: 14),
        if (settled && stated.isEmpty)
          factStrip(Icons.help_outline, tr('unknown'), strong: true),
        for (final row in stated)
          factStrip(
            Icons.campaign_outlined,
            row['text'] as String,
            strong: true,
          ),
        ?familyCheck(),
        for (final row in all)
          if (row['id'] == 'date') ...[
            factStrip(Icons.event_outlined, row['text'] as String),
            ?remindButton(row),
          ],
        if (rows('issues').isNotEmpty) ...[
          factStrip(Icons.help_outline, tr(issueText)),
          if (canAdd && issueText == 'partial')
            TextButton.icon(
              onPressed: busy ? null : addSide,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(tr('add')),
            ),
        ],
        const SizedBox(height: 4),
        if (settled && !busy && all.isNotEmpty) quickActions(),
        ...conversation(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: TextButton.icon(
                onPressed: () => setState(() => whole = true),
                icon: const Icon(Icons.expand_less),
                label: Text(tr('seeAll')),
              ),
            ),
            IconButton(
              onPressed: busy ? null : reset,
              tooltip: tr('new'),
              icon: const Icon(Icons.document_scanner_outlined),
            ),
          ],
        ),
      ],
    );
  }

  /// Everything was read, but only after the photo was cleared up.
  String get issueText =>
      rows('issues').every((issue) => issue['code'] == 'hard_to_read')
      ? 'hardPhoto'
      : 'partial';

  Widget factStrip(IconData icon, String words, {bool strong = false}) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: strong
          ? const EdgeInsets.all(14)
          : const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: strong ? amber : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: strong ? amberInk : soft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              words,
              style: strong
                  ? style?.copyWith(fontWeight: FontWeight.w600)
                  : style,
            ),
          ),
        ],
      ),
    );
  }

  /// Allergens saved for the family, looked up in the label on this phone.
  /// Nothing about them is sent. It says only what was or was not seen, because
  /// a label that does not name an allergen does not make the food free of it.
  Widget? familyCheck() {
    final cared = people.where((person) => person.allergens.isNotEmpty);
    if (cared.isEmpty || rows('pendingSections').isNotEmpty) return null;
    final seen = {
      for (final row in [...rows('declarations'), ...rows('ingredientItems')])
        ...((row['allergens'] as List?) ?? []).cast<String>(),
    };
    String names(Iterable<String> codes) => codes.map(tr).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final person in cared)
          if (allergensSeen(person.allergens, seen) case final found)
            factStrip(
              Icons.person_outline,
              tr(found.isEmpty ? 'familyUnseen' : 'familySeen')
                  .replaceAll('{name}', person.name)
                  .replaceAll(
                    '{x}',
                    names(found.isEmpty ? person.allergens : found),
                  ),
              strong: found.isNotEmpty,
            ),
      ],
    );
  }

  Widget? failureNotice() => problem == null
      ? null
      : Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Semantics(
            liveRegion: true,
            child: NoticeBox(
              kind: NoticeKind.problem,
              text: tr(switch (problem) {
                'expired' => 'expired',
                'partSkipped' => 'partSkipped',
                _ => 'error',
              }),
              action: problem == 'expired' ? tr('new') : null,
              onAction: reset,
            ),
          ),
        );

  Widget startingNotice() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Semantics(
      liveRegion: true,
      child: NoticeBox(icon: Icons.hourglass_top, text: tr('starting')),
    ),
  );

  /// White to the bottom edge of the screen, behind the system buttons.
  Widget askArea() => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: line)),
    ),
    child: SafeArea(
      top: false,
      child: centred(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: AskBar(
            key: askBar,
            asking: asking,
            locale: locale,
            suggestions: ((result?['suggestions'] as List?) ?? [])
                .cast<String>(),
            packSize: packSize,
            canType: offers('questionLocales'),
            canSpeak: offers('voiceLocales'),
            onStart: () => unawaited(stop()),
          ),
        ),
      ),
    ),
  );

  /// Keeps the page readable on a tablet.
  Widget centred(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );

  bool get atCamera => crop == null && (result == null || adding);
  String get scanLabel => atCamera ? 'captureAction' : 'new';

  /// The scanner button takes the photo on the camera screen, and starts a new
  /// scan from anywhere else.
  VoidCallback? get scanAction {
    if (config == null || busy || taking) return null;
    if (!atCamera) return () => unawaited(reset());
    return () => unawaited(camera == null ? openCamera() : capture());
  }

  Widget header() {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 6),
      child: Row(
        children: [
          IconButton.filled(
            onPressed: scanAction,
            tooltip: tr(scanLabel),
            style: IconButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              // The logo keeps its colours while it cannot be used.
              disabledBackgroundColor: colors.primary,
              disabledForegroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.document_scanner_outlined, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Uttachathu',
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 23,
                      height: 1.2,
                    ),
                  ),
                ),
                if (fixture)
                  Text(
                    tr('fixtureBadge'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: ink),
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            enabled: !busy,
            initialValue: locale,
            tooltip: languages[locale],
            onSelected: (value) => unawaited(choose(value)),
            itemBuilder: (_) => languageItems,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border.all(color: ink, width: 1.5),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.translate, size: 20, color: ink),
                  // The name does not fit beside the title in very large text.
                  if (MediaQuery.textScalerOf(context).scale(10) < 14) ...[
                    const SizedBox(width: 6),
                    Text(
                      languages[locale]!,
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: close,
            tooltip: tr('close'),
            color: ink,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  bool offers(String list) => ((config?[list] as List?) ?? []).contains(locale);

  bool get canAsk =>
      crop == null &&
      !adding &&
      !busy &&
      problem != 'expired' &&
      ['ready', 'partial'].contains(result?['state']);

  void submitCode() {
    final code = access.text.trim();
    if (problem == 'access_required' && code.isEmpty) return;
    api.accessKey = code;
    triedCode = code.isNotEmpty;
    unawaited(connect());
  }

  /// Shown until the server accepts the app.
  Widget connection() {
    final needsCode = problem == 'access_required';
    return Panel(
      icon: needsCode ? Icons.lock_outline : Icons.wifi_off,
      title: tr(needsCode ? 'access' : 'connect'),
      children: [
        if (starting)
          startingNotice()
        else if (!needsCode || triedCode)
          NoticeBox(
            kind: NoticeKind.problem,
            text: tr(needsCode ? 'accessWrong' : 'offline'),
          )
        else
          Text(tr('accessHelp')),
        if (needsCode) ...[
          const SizedBox(height: 12),
          TextField(
            controller: access,
            obscureText: !codeShown,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => submitCode(),
            decoration: InputDecoration(
              labelText: tr('access'),
              suffixIcon: IconButton(
                tooltip: tr(codeShown ? 'hideCode' : 'showCode'),
                onPressed: () => setState(() => codeShown = !codeShown),
                icon: Icon(
                  codeShown
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton(
          onPressed: starting ? null : submitCode,
          child: Text(tr(needsCode ? 'connect' : 'tryAgain')),
        ),
      ],
    );
  }

  /// A picture between its heading and its buttons. The buttons stay on screen,
  /// and the rest scrolls when large text leaves too little room.
  Widget stage({
    List<Widget> top = const [],
    required Widget picture,
    required List<Widget> bottom,
  }) => LayoutBuilder(
    builder: (context, box) {
      const sides = EdgeInsets.symmetric(horizontal: 20);
      final large = MediaQuery.textScalerOf(context).scale(10) > 13;
      final short = box.maxHeight < 460;
      final heading = Padding(
        padding: sides,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: top,
        ),
      );
      final buttons = Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: bottom,
        ),
      );
      if (!large && !short) {
        return Column(
          children: [
            heading,
            Expanded(
              child: Padding(padding: sides, child: picture),
            ),
            buttons,
          ],
        );
      }
      return Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  heading,
                  Padding(
                    padding: sides,
                    child: SizedBox(
                      height: (box.maxHeight * .6).clamp(220, 420),
                      child: picture,
                    ),
                  ),
                  if (short) buttons,
                ],
              ),
            ),
          ),
          if (!short) buttons,
        ],
      );
    },
  );

  Widget viewfinder() {
    final active = camera;
    final text = Theme.of(context).textTheme;
    final ready = active != null && active.value.isInitialized;
    final denied = cameraDenied && !ready;
    return stage(
      top: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      tr('capture'),
                      style: text.titleLarge?.copyWith(color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('guide'),
                    style: text.bodyMedium?.copyWith(
                      color: const Color(0xffc3cec7),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: showGuide,
              tooltip: tr('howTitle'),
              color: Colors.white,
              icon: const Icon(Icons.help_outline),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      picture: denied
          ? Center(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NoticeBox(
                      kind: NoticeKind.unclear,
                      icon: Icons.no_photography_outlined,
                      text: tr('cameraError'),
                    ),
                    FilledButton(
                      onPressed: openCamera,
                      child: Text(tr('tryAgain')),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: taking ? null : pickPhoto,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(tr('gallery')),
                    ),
                  ],
                ),
              ),
            )
          // The whole frame is shown, so the corners mark what is really kept.
          : Center(
              child: AspectRatio(
                aspectRatio: ready
                    ? active.value.previewSize!.height /
                          active.value.previewSize!.width
                    : 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: ColoredBox(
                    color: const Color(0xff1b2420),
                    child: ready
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              GestureDetector(
                                onTapDown: (tap) => unawaited(focus(tap)),
                                child: CameraPreview(active, key: preview),
                              ),
                              const FractionallySizedBox(
                                widthFactor: .9,
                                heightFactor: .9,
                                child: CropCorners(),
                              ),
                            ],
                          )
                        : const Icon(
                            Icons.photo_camera_outlined,
                            color: Colors.white54,
                            size: 48,
                          ),
                  ),
                ),
              ),
            ),
      bottom: [
        if (ready)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              stageButton(
                icon: torch ? Icons.flash_on : Icons.flash_off,
                label: tr(torch ? 'torchOff' : 'torchOn'),
                on: torch,
                onPressed: taking ? null : toggleTorch,
              ),
              Flexible(
                child: ShutterButton(
                  label: tr(oneTap ? 'scanNow' : 'captureAction'),
                  onPressed: taking ? null : capture,
                ),
              ),
              stageButton(
                icon: Icons.photo_library_outlined,
                label: tr('gallery'),
                onPressed: taking ? null : pickPhoto,
              ),
            ],
          ),
        if (fixture && !adding)
          TextButton(onPressed: synthetic, child: Text(tr('fixture'))),
        if (adding)
          TextButton(onPressed: stopAdding, child: Text(tr('cancel'))),
      ],
    );
  }

  Widget stageButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool on = false,
  }) => IconButton(
    tooltip: label,
    iconSize: 26,
    padding: const EdgeInsets.all(14),
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: on ? mango : const Color(0xff2a3530),
      foregroundColor: on ? ink : Colors.white,
      disabledBackgroundColor: const Color(0xff2a3530),
      disabledForegroundColor: Colors.white54,
    ),
    icon: Icon(icon),
  );

  Widget review() => stage(
    top: [
      if (unclear && !busy)
        Semantics(
          liveRegion: true,
          child: NoticeBox(
            kind: NoticeKind.unclear,
            icon: dark ? Icons.dark_mode_outlined : Icons.blur_on,
            text: tr(dark ? 'dark' : 'blurry'),
          ),
        ),
    ],
    picture: Center(
      child: switch (crop ?? photos.values.lastOrNull) {
        final bytes? => ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              Image.memory(bytes, fit: BoxFit.contain),
              if (busy) Positioned.fill(child: ReadingSweep(felt: !starting)),
            ],
          ),
        ),
        null => const SizedBox.shrink(),
      },
    ),
    bottom: [
      if (busy) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            tr(
              starting
                  ? 'starting'
                  : slow
                  ? 'waiting'
                  : 'reading',
            ),
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(height: 14),
        LinearProgressIndicator(
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 24),
      ] else if (unclear) ...[
        FilledButton.icon(
          onPressed: () => retake(light: dark),
          icon: Icon(dark ? Icons.flashlight_on_outlined : Icons.replay),
          label: Text(tr(dark ? 'retakeLight' : 'retake')),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: config == null ? null : send,
          icon: const Icon(Icons.arrow_forward),
          label: Text(tr('sendAnyway')),
        ),
      ] else ...[
        FilledButton.icon(
          onPressed: config == null ? null : send,
          icon: const Icon(Icons.arrow_forward),
          label: Text(tr('send')),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: retake,
          icon: const Icon(Icons.replay),
          label: Text(tr('retake')),
        ),
      ],
    ],
  );

  Widget results() {
    final all = rows('localizedSections');
    List<Record> only(bool Function(Record row) test) =>
        all.where(test).toList();
    // Allergens come first, because missing them matters most.
    final allergens = only((row) => row['kind'] == 'declaration');
    final glance = only((row) => ['date', 'diet'].contains(row['id']));
    final who = only((row) => row['kind'] == 'who');
    final maker = only((row) => row['kind'] == 'maker');
    final rest = only(
      (row) => !const {
        'declaration',
        'date',
        'diet',
        'who',
        'maker',
      }.contains(row['kind']),
    );
    // A date or mark that was not seen is only a small note, at the end.
    final noDate = all.where((row) => row['id'] == 'date_missing').firstOrNull;
    final noMark = all.where((row) => row['id'] == 'diet_missing').firstOrNull;
    final settled = rows('pendingSections').isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy)
          Panel(
            children: [
              Text(
                tr(
                  result?['state'] == 'translating' ? 'translating' : 'reading',
                ),
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
            ],
          ),
        if (settled && !busy && all.isNotEmpty) quickActions(),
        packSummary(),
        if (settled &&
            rows('packs').isEmpty &&
            (result?['conflicts'] as List? ?? []).isEmpty &&
            rows('nutrients').any(isSugar))
          NoticeBox(
            icon: Icons.shopping_bag_outlined,
            text: tr('packMissing'),
            action: canAdd ? tr('add') : null,
            onAction: busy ? null : addSide,
          ),
        if (settled && all.every((row) => row['kind'] != 'declaration'))
          NoticeBox(kind: NoticeKind.unclear, text: tr('unknown')),
        if (settled && nothingFound)
          NoticeBox(
            kind: NoticeKind.unclear,
            text: tr('nothingFound'),
            action: result?['state'] == 'failed' || !canAdd ? null : tr('add'),
            onAction: busy ? null : addSide,
          )
        else if (rows('issues').isNotEmpty)
          NoticeBox(kind: NoticeKind.unclear, text: tr(issueText)),
        for (final section in allergens) sectionPanel(section),
        ?familyCheck(),
        if (glance.isNotEmpty) shortFacts(glance),
        if (rows('packs').length == 1 &&
            PortionPanel.lines(rows('packTotals')).isNotEmpty)
          PortionPanel(
            key: ValueKey((id, packSize)),
            locale: locale,
            pack: rows('packs').single,
            totals: rows('packTotals'),
          ),
        for (final section in rest) sectionPanel(section),
        nutrition(),
        for (final group in (result?['conflicts'] as List? ?? []))
          Panel(
            icon: Icons.compare_arrows,
            title: tr('conflict'),
            children: [
              for (final fact in (group as List).cast<Record>())
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => change({'evidenceId': fact['id']}),
                    child: Text(fact['original'] as String),
                  ),
                ),
            ],
          ),
        for (final section in who)
          WhoPanel(
            title: tr('whoSays'),
            section: section,
            listen: section['playback'] == true
                ? listenIcon('who', {'sectionId': 'who'})
                : null,
          ),
        if (maker.isNotEmpty) shortFacts(maker),
        if (settled && noDate != null)
          NoticeBox(icon: Icons.event_outlined, text: noDate['text'] as String),
        if (settled && noMark != null)
          NoticeBox(icon: Icons.crop_square, text: noMark['text'] as String),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(20),
            child: ExpansionTile(
              leading: const Icon(Icons.image_search, color: soft),
              title: Text(
                tr('original'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              shape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                for (final photo in photos.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Image.memory(photo, height: 180),
                  ),
                for (final record in rows('facts'))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(record['original'] as String),
                  ),
              ],
            ),
          ),
        ),
        if (canAdd)
          FilledButton.icon(
            onPressed: busy ? null : addSide,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(tr('add')),
          )
        else
          NoticeBox(icon: Icons.photo_library_outlined, text: tr('photoLimit')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: reset,
          icon: const Icon(Icons.document_scanner_outlined),
          label: Text(tr('new')),
        ),
        ...conversation(),
      ],
    );
  }

  List<Widget> conversation() => [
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
      QuestionBubble(
        question: question,
        editLabel: tr('editQuestion'),
        onEdit: () => askBar.currentState?.edit(question),
      ),
  ];

  /// Read everything aloud, and share.
  Widget quickActions() {
    final reading = playing == 'all' || loading == 'all';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          if (offers('speechLocales'))
            Expanded(
              child: FilledButton.icon(
                onPressed: readAll,
                icon: loading == 'all'
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(playing == 'all' ? Icons.stop : Icons.volume_up),
                label: Text(tr(reading ? 'stop' : 'readAll')),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 8),
          IconButton.outlined(
            onPressed: shareResult,
            tooltip: tr('share'),
            padding: const EdgeInsets.all(12),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
    );
  }

  /// Nothing but plain wording, as on many rice bags, or nothing at all.
  bool get nothingFound =>
      result?['state'] == 'failed' ||
      rows('localizedSections').any((row) => row['kind'] == 'details');

  bool get canAdd =>
      rows('panels').length < ((config?['maxPhotos'] as int?) ?? 6);

  void addSide() {
    unawaited(stop());
    setState(() => adding = true);
    unawaited(openCamera());
  }

  static bool isSugar(Record row) =>
      const {'totalSugars', 'addedSugars'}.contains(row['nutrientId']);

  bool get packGuessed => rows('packs').any((pack) => pack['inferred'] == true);

  Record? get packSugar {
    final sugars = rows('packTotals').where(isSugar);
    return sugars
            .where((line) => line['nutrientId'] == 'totalSugars')
            .firstOrNull ??
        sugars.firstOrNull;
  }

  /// Sugar in the whole pack. Added sugars are part of the total, so the two
  /// are never summed.
  Widget packSummary() {
    final theme = Theme.of(context);
    final sugars = rows('packTotals').where(isSugar).toList();
    final total = sugars
        .where((line) => line['nutrientId'] == 'totalSugars')
        .firstOrNull;
    final added = sugars
        .where((line) => line['nutrientId'] == 'addedSugars')
        .firstOrNull;
    final main = packSugar;
    if (main == null) return const SizedBox.shrink();
    final fact = rows(
      'nutrients',
    ).where((row) => row['id'] == main['id']).firstOrNull;
    final size = '${main['quantity']} ${main['quantityUnit']}';
    String amount(Record line) => '${line['displayAmount']} ${line['unit']}';
    return Panel(
      children: [
        if (packGuessed)
          NoticeBox(kind: NoticeKind.unclear, text: tr('packGuessed')),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(main['nutrientId'] as String),
                style: theme.textTheme.titleLarge,
              ),
              SizedBox(
                width: double.infinity,
                // The pack size moves to its own line in very large text.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 16,
                  children: [
                    Stamp(
                      done: !busy,
                      child: Text(
                        amount(main),
                        style: theme.textTheme.displayLarge?.copyWith(
                          fontSize: 68,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                          letterSpacing: -2,
                          color: ink,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        '${tr('thisPack')} · $size',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: soft,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (total != null && added != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: ink, width: 2)),
            ),
            child: Text(
              '${tr('ofWhichAdded')}: ${amount(added)}',
              style: theme.textTheme.titleMedium,
            ),
          ),
        if (fact != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${tr('calculated')}: ${fact['amount']} ${fact['unit']} × $size ÷ '
              '${fact['basisQuantity']} ${fact['basisUnit']}',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  /// The pack size to show beside the sugar question, when there is only one.
  String? get packSize {
    final packs = rows('packs');
    if (packs.length != 1) return null;
    return '${packs.single['quantity']} ${packs.single['unit']}';
  }

  static IconData iconFor(Object? kind) => switch (kind) {
    'declaration' => Icons.campaign_outlined,
    'details' => Icons.inventory_2_outlined,
    'date' => Icons.event_outlined,
    'diet' => Icons.crop_square,
    'maker' => Icons.factory_outlined,
    _ => Icons.format_list_bulleted,
  };

  Widget? listenTo(Record section) => section['playback'] == true
      ? listenIcon(section['id'] as String, {'sectionId': section['id']})
      : null;

  Widget? keptInEnglish(Record section) =>
      (section['untranslated'] as List? ?? []).isEmpty
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            tr('englishKept'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );

  /// One-line facts, such as the date and the vegetarian mark, on one card.
  Widget shortFacts(List<Record> sections) => Panel(
    children: [
      for (final (index, section) in sections.indexed) ...[
        if (index > 0) const Divider(height: 25),
        PanelTitle(
          icon: iconFor(section['kind']),
          title: tr(section['kind'] as String),
          trailing: listenTo(section),
        ),
        Text(
          section['text'] as String,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        ?keptInEnglish(section),
        ?remindButton(section),
      ],
    ],
  );

  /// Only for a date that is far enough ahead to be reminded of.
  Widget? remindButton(Record section) {
    final until = DateTime.tryParse(section['until'] as String? ?? '');
    if (until == null || Reminders.open(until, DateTime.now()).isEmpty) {
      return null;
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => unawaited(remind(until)),
        icon: const Icon(Icons.notifications_outlined),
        label: Text(tr('remind')),
      ),
    );
  }

  Widget sectionPanel(Record section) {
    final theme = Theme.of(context);
    final explained = [
      if (section['kind'] == 'ingredients')
        for (final item in rows('ingredientItems'))
          if (item['explained'] == true && item['factId'] == section['id'])
            item,
    ];
    return Panel(
      highlight: section['kind'] == 'declaration',
      icon: iconFor(section['kind']),
      title: tr(section['kind'] as String),
      trailing: listenTo(section),
      children: [
        Text(
          section['text'] as String,
          style: section['kind'] == 'declaration'
              ? theme.textTheme.titleLarge
              : theme.textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
        ?keptInEnglish(section),
        if (explained.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('tapIngredient'), style: theme.textTheme.bodySmall),
          Wrap(
            spacing: 8,
            children: [
              for (final item in explained)
                ActionChip(
                  avatar: const Icon(Icons.info_outline, size: 18),
                  label: Text(itemName(item)),
                  onPressed: busy ? null : () => explain(item),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget nutrition() {
    final nutrients = mainRows(rows('nutrients'));
    if (nutrients.isEmpty) return const SizedBox.shrink();
    final totals = rows('derived');
    final lines = [
      for (final fact in nutrients)
        (
          fact: fact,
          total: printed
              ? null
              : totals.where((line) => line['id'] == fact['id']).firstOrNull,
        ),
    ];
    final amounts = {for (final line in lines) basis(line.fact, line.total)};
    // The amount is printed once when every row shares it.
    final shared = amounts.length == 1 ? amounts.single : null;
    return Panel(
      icon: Icons.table_chart_outlined,
      title: tr('nutrition'),
      trailing: offers('speechLocales')
          ? listenIcon('nutrition', {
              'sectionId': 'nutrition',
              if (!printed && totals.isNotEmpty) ...{
                'quantity': totals.first['quantity'],
                'unit': totals.first['quantityUnit'],
              },
            })
          : null,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(tr('printed')),
              selected: printed,
              onSelected: busy
                  ? null
                  : (_) {
                      Haptics.choice();
                      unawaited(stop());
                      setState(() => printed = true);
                    },
            ),
            for (final pack in rows('packs'))
              ChoiceChip(
                label: Text(
                  [tr('whole'), '·', pack['quantity'], pack['unit']].join(' '),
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
                        Haptics.choice();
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
        const SizedBox(height: 10),
        // Ruled like the table on a pack.
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: ink, width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (shared != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: ink, width: 2)),
                  ),
                  child: Text(
                    shared,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              for (final (index, line) in lines.indexed) ...[
                if (index > 0) const Divider(height: 1),
                nutrient(
                  line.fact,
                  line.total,
                  showBasis: shared == null,
                  part: index > 0 && isPart(nutrients, index),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// What an amount refers to, such as "As printed · 100 ml".
  String basis(Record fact, Record? total) => [
    tr(total == null ? 'printed' : 'calculated'),
    '·',
    if (total == null && fact['basisKind'] == 'serve') tr('serving'),
    ?(total?['quantity'] ?? fact['basisQuantity']),
    ?(total?['quantityUnit'] ?? fact['basisUnit']),
  ].join(' ');

  /// Set in under the amount it is part of, as on a pack.
  static bool isPart(List<Record> rows, int index) =>
      switch (rows[index]['nutrientId']) {
        'addedSugars' => rows[index - 1]['nutrientId'] == 'totalSugars',
        'saturatedFat' || 'transFat' => const {
          'fat',
          'saturatedFat',
          'transFat',
        }.contains(rows[index - 1]['nutrientId']),
        _ => false,
      };

  Widget nutrient(
    Record fact,
    Record? total, {
    required bool showBasis,
    required bool part,
  }) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(part ? 28 : 12, 9, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(fact['nutrientId'] as String),
                    style: theme.textTheme.bodyLarge,
                  ),
                  if (showBasis)
                    Text(basis(fact, total), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              [
                total?['displayAmount'] ?? printedAmount(fact),
                fact['unit'],
              ].join(' '),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The amount with its < or ≤ sign, as it is on the label.
String printedAmount(Record fact) {
  final mark = switch (fact['comparison']) {
    'lessThan' => '<',
    'atMost' => '≤',
    _ => '',
  };
  return '$mark${fact['amount']}';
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

/// What WHO publishes about the ingredients, in three groups of our own. The
/// colours only tell the groups apart, so none is red or green.
class WhoPanel extends StatelessWidget {
  const WhoPanel({
    super.key,
    required this.title,
    required this.section,
    this.listen,
  });
  final String title;
  final Record section;
  final Widget? listen;

  static const colours = {
    'A': Color(0xff1f5f8b),
    'B': Color(0xff6a4a8c),
    'C': Color(0xff7a4f1d),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Panel(
      icon: Icons.public,
      title: title,
      trailing: listen,
      children: [
        Text(section['about'] as String, style: theme.textTheme.bodySmall),
        for (final part in (section['groups'] as List).cast<Record>()) ...[
          const SizedBox(height: 14),
          MergeSemantics(
            child: Row(
              children: [
                Container(
                  constraints: const BoxConstraints(minWidth: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colours[part['group']],
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    part['group'] as String,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    part['title'] as String,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final row in (part['rows'] as List).cast<Record>())
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: colours[part['group']]!, width: 4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row['name'] as String, style: theme.textTheme.bodyLarge),
                  if ((row['note'] as String).isNotEmpty)
                    Text(
                      row['note'] as String,
                      style: theme.textTheme.bodyMedium,
                    ),
                  Text(
                    row['title'] as String,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
        if ((section['rest'] as String).isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(section['rest'] as String, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}

/// Everything that leaves the phone, agreed to once before the first scan.
class AgreeSheet extends StatelessWidget {
  const AgreeSheet({
    super.key,
    required this.locale,
    required this.notices,
    required this.done,
  });
  final String locale;
  final Record notices;

  /// Already agreed to, so the sheet is only for reading.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final voice = notices['voiceNotice'] as String?;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              wording(locale, done ? 'agreed' : 'agreeTitle'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(wording(locale, 'agreeWhy'), style: theme.textTheme.bodyLarge),
            const SizedBox(height: 16),
            for (final (icon, text) in [
              (Icons.photo_camera_outlined, notices['photoNotice'] as String?),
              (Icons.chat_outlined, notices['questionNotice'] as String?),
              (
                Icons.mic_none,
                voice == null ? null : '${wording(locale, 'voiceWhy')} $voice',
              ),
            ])
              if (text != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 22, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(text, style: theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
            if (done)
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(wording(locale, 'close')),
              )
            else ...[
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(wording(locale, 'agree')),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(wording(locale, 'notNow')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Three steps for someone who has not scanned a pack before.
class ScanGuide extends StatelessWidget {
  const ScanGuide({
    super.key,
    required this.locale,
    this.onAgreed,
    this.reminders,
    this.onReminders,
    this.onQuick,
  });
  final String locale;

  /// Opens the notices again, once they have been agreed to.
  final VoidCallback? onAgreed;

  /// The button to list these is shown only when there are some.
  final Future<List<Reminder>>? reminders;
  final VoidCallback? onReminders;

  /// Shows how to open the small panel without going to the app.
  final VoidCallback? onQuick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              wording(locale, 'howTitle'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            for (final (icon, step) in [
              (Icons.flip_camera_android_outlined, 'howSide'),
              (Icons.zoom_in, 'howClose'),
              (Icons.photo_camera_outlined, 'howPhoto'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(radius: 24, child: Icon(icon, size: 26)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        wording(locale, step),
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(wording(locale, 'howDone')),
            ),
            if (onQuick != null)
              TextButton.icon(
                onPressed: onQuick,
                icon: const Icon(Icons.bolt),
                label: Text(wording(locale, 'quickTitle')),
              ),
            FutureBuilder(
              future: reminders,
              builder: (_, found) => found.data?.isEmpty ?? true
                  ? const SizedBox.shrink()
                  : TextButton(
                      onPressed: onReminders,
                      child: Text(wording(locale, 'remindList')),
                    ),
            ),
            if (onAgreed != null)
              TextButton(
                onPressed: onAgreed,
                child: Text(wording(locale, 'agreed')),
              ),
          ],
        ),
      ),
    );
  }
}
