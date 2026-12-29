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
import 'diary_look.dart';
import 'food.dart';
import 'haptics.dart';
import 'home.dart';
import 'language.dart';
import 'look.dart';
import 'mic.dart';
import 'pack_view.dart';
import 'packs.dart';
import 'profiles.dart';
import 'quick.dart';
import 'reminders.dart';
import 'store.dart';
import 'tour.dart';
import 'voice.dart';

/// Android passes "quick" when the scanner is opened as a small panel.
void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Haptics.prepare());
  runApp(Uttachathu(store: Store(), quick: args.contains('quick')));
}

class Uttachathu extends StatelessWidget {
  const Uttachathu({
    super.key,
    this.api,
    this.mic,
    this.voice,
    this.store,
    this.quick = false,
  });
  final ScanApi? api;
  final Mic? mic;
  final Voice? voice;

  /// Where scans and the diary are kept. Without it there is only the scanner.
  final Store? store;

  /// A panel over the app behind, showing only the key facts at first.
  final bool quick;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uttachathu',
    debugShowCheckedModeBanner: false,
    theme: appTheme,
    home: switch (store) {
      final store? when !quick => Home(
        store: store,
        api: api,
        scanner: scanner,
      ),
      _ => scanner(),
    },
  );

  Widget scanner() =>
      Scanner(api: api, mic: mic, voice: voice, store: store, quick: quick);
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

/// Where a scan is saved, and the save that is under way.
class _Kept {
  int? id;
  Future<void> saving = Future.value();
}

class Scanner extends StatefulWidget {
  const Scanner({
    super.key,
    this.api,
    this.mic,
    this.voice,
    this.store,
    this.quick = false,
  });
  final ScanApi? api;
  final Mic? mic;
  final Voice? voice;
  final Store? store;
  final bool quick;
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner>
    with WidgetsBindingObserver, PackCards<Scanner> {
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
  @override
  Record? result;
  Uint8List? crop;
  bool unclear = false; // the photo waiting to be sent looks blurred or dark
  final Map<String, Uint8List> photos = {};
  @override
  String locale = 'en-IN';
  String? id;
  String? token;
  String? problem;
  bool triedCode = false;
  bool touring = false; // the first screens are open, so the camera waits
  bool ready =
      false; // the code and the notices are settled, so scanning can start
  bool welcoming = false;
  String? agreed; // the version of the notices this phone has agreed to
  bool codeShown = false;
  @override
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
  @override
  List<Person> people = [];
  String? playing;
  String? loading;
  bool torch = false;
  int generation = 0;
  int cameraGeneration = 0;
  int audioGeneration = 0;

  /// The place of this scan among the saved packs. A new scan gets a new one, so
  /// that a slow save of the old scan cannot end up in it.
  _Kept kept = _Kept();

  bool get offline => config == null && problem != null;
  bool get fixture => config?['fixture'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    asking.addListener(followAnswers);
    unawaited(settings());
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
    agreed = prefs.getString('agreed');
    setState(
      () => locale = languages.containsKey(selected) ? selected : 'en-IN',
    );
    unawaited(loadPeople());
    // A phone that was let in before opens on the camera, without waiting for
    // the server to wake up. Any other phone settles the code and notices first.
    final code = prefs.getString('code');
    if (code != null) {
      if (code.isNotEmpty) api.accessKey = code;
      ready = agreed != null;
    }
    unawaited(openCamera());
    await connect();
  }

  /// The access code, then the notices, then the camera.
  /// Saying "not now" to the notices still lets someone look around. They are
  /// asked again before anything is sent.
  Future<void> welcome() async {
    if (touring || welcoming || config == null || !mounted) return;
    welcoming = true;
    try {
      if (!ready && !hasAgreed) await agree();
    } finally {
      welcoming = false;
    }
    if (!mounted) return;
    setState(() => ready = true);
    if (atCamera) await openCamera();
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
        unawaited(welcome());
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('code', api.accessKey ?? '');
    } catch (e) {
      final code = e is ScanError ? e.code : 'unavailable';
      if (mounted) {
        setState(() {
          problem = code;
          if (code == 'access_required') ready = false;
        });
        unawaited(releaseCamera());
      }
      if (code == 'access_required') {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('code');
      }
    } finally {
      connecting = false;
    }
  }

  /// What the app does and what to photograph, again from the help page.
  Future<void> showTour() async {
    touring = true;
    await releaseCamera();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Tour(
          locale: locale,
          onLanguage: (value) => unawaited(choose(value)),
          onFamily: () => unawaited(showPeople()),
          onQuick: () => unawaited(showQuickAccess()),
        ),
      ),
    );
    touring = false;
    await welcome();
  }

  Future<void> showHelp() async {
    final reminders = Reminders.all();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => HelpPage(
          locale: locale,
          onTour: () => unawaited(showTour()),
          onFamily: () => unawaited(showPeople()),
          onQuick: () => unawaited(showQuickAccess()),
          reminders: reminders,
          onReminders: () => unawaited(showReminders()),
          onAgreed: hasAgreed ? () => unawaited(showNotices()) : null,
        ),
      ),
    );
  }

  Future<void> showQuickAccess() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => QuickAccessSheet(locale: locale),
  );

  Future<void> showPeople() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          PeopleSheet(locale: locale, selected: null, onSelect: (_) {}),
    );
    await loadPeople();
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
    if (!ready || offline || opening || touring) return;
    if (camera != null || !mounted) return;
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
      if ((reply['pendingSections'] as List).isEmpty) return keepText();
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
  }

  /// Saves the text of a finished label on this phone, or updates it after
  /// another side or another language. A failed save must not hide the result.
  void keepText() {
    final store = widget.store, read = result, place = kept;
    if (store == null || read == null) return;
    if (!const {'ready', 'partial'}.contains(read['state'])) return;
    final name = packName(read, tr('thisPack'));
    place.saving = place.saving.then((_) async {
      try {
        place.id = await store.keepScan(read, name, id: place.id);
        if (mounted) setState(() {});
      } catch (error) {
        debugPrint('Scan was not saved: $error');
      }
    });
  }

  Future<void> addFood() async {
    final store = widget.store!, id = kept.id;
    final pack = id == null ? null : await store.pack(id);
    if (pack == null || !mounted) return;
    await stop();
    if (!mounted) return;
    final diary = Diary(store)..locale = locale;
    await openFood(context, diary, pack: pack);
    diary.dispose();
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
      if ((reply['pendingSections'] as List).isNotEmpty) {
        await poll(attempt);
      } else {
        keepText();
      }
    } catch (error) {
      if (mounted && generation == attempt) {
        setState(() => problem = failure(error));
      }
    } finally {
      if (mounted && generation == attempt) setState(() => busy = false);
    }
  }

  Future<void> changeLanguage() async {
    final next = await pickLanguage(context, locale);
    if (next != null && mounted) await choose(next);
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

  @override
  void Function(Record item) get onExplain =>
      (item) => unawaited(explain(item));

  @override
  Future<bool> choosePack(Record pack) async {
    await change({'quantity': pack['quantity'], 'unit': pack['unit']});
    return problem == null;
  }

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

  @override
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

  @override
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
      kept = _Kept();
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
    // Back to the diary when it was opened from there.
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      await SystemNavigator.pop();
    }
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
    final outside = offline || !ready;
    final staged =
        !outside && (atCamera || crop != null || result == null || beingRead);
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
                body: panel(staged: staged, outside: outside),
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
                      child: staged ? cameraPage() : resultPage(outside),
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

  Widget resultPage(bool outside) => SafeArea(
    top: false,
    bottom: !canAsk,
    child: centred(
      Column(
        children: [
          const SizedBox(height: 14),
          if (!outside) ?failureNotice(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: outside ? connection() : results(),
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
  Widget panel({required bool staged, required bool outside}) {
    final brief = !staged && !outside && !needsWhole;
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
                          child: staged ? cameraPage() : resultPage(outside),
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
                LanguageButton(
                  locale: locale,
                  small: true,
                  onPressed: busy ? null : changeLanguage,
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
    if (config == null || !ready || busy || taking) return null;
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
          LanguageButton(
            locale: locale,
            // The name does not fit beside the title in very large text.
            small: MediaQuery.textScalerOf(context).scale(10) >= 14,
            onPressed: busy ? null : changeLanguage,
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

  @override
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
    if (problem == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 72),
        child: Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                if (config == null)
                  const SizedBox.square(
                    dimension: 88,
                    child: CircularProgressIndicator(strokeWidth: 5),
                  ),
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: leaf,
                  child: Icon(
                    Icons.document_scanner_outlined,
                    size: 32,
                    color: mango,
                  ),
                ),
              ],
            ),
            if (starting) ...[const SizedBox(height: 28), startingNotice()],
          ],
        ),
      );
    }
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
              flex: 2,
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
            const SizedBox(width: 10),
            Flexible(
              child: FilledButton.tonalIcon(
                onPressed: showHelp,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff26322c),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 20),
                label: Text(tr('help'), maxLines: 2),
              ),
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
        if (kept.id != null && !busy && !widget.quick) ...[
          FilledButton.icon(
            onPressed: addFood,
            style: FilledButton.styleFrom(
              backgroundColor: mango,
              foregroundColor: ink,
            ),
            icon: const Icon(Icons.restaurant),
            label: Text(tr('hadThis')),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 12),
            child: Text(
              tr('savedHere'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
        ...labelCards(),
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

  bool get canAdd =>
      rows('panels').length < ((config?['maxPhotos'] as int?) ?? 6);

  @override
  Object? get packKey => id;

  @override
  void Function(Record fact) get onSettle =>
      (fact) => unawaited(change({'evidenceId': fact['id']}));

  @override
  VoidCallback? get onAddSide => canAdd ? addSide : null;

  void addSide() {
    unawaited(stop());
    setState(() => adding = true);
    unawaited(openCamera());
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
