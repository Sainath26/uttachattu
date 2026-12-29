import { Api, failure, pause, ScanError, stillStarting, type Rec } from './api';
import { feel } from './feel';
import { isMissing } from './label';
import { blurLimit, darkLimit, dimLimit, examplePhoto, photoFromFile, photoFromVideo, type Photo } from './photo';
import { codesOf, loadPeople, savePeople, saved, type Person } from './saved';
import { Mic, Voice } from './sound';
import { languages, wording } from './words';

export type Sheet =
  | { kind: 'agree' }
  | { kind: 'language' }
  | { kind: 'people'; choosing: boolean }
  | { kind: 'explain'; name: string; reply: Rec }
  | { kind: 'proof'; facts: Rec[] }
  | { kind: 'share' }
  | { kind: 'remind'; until: Date };

export type AskPhase = 'idle' | 'listening' | 'hearing' | 'answering';

export interface Exchange {
  question: string;
  answer: Rec;
}

const longestQuestion = 15; // seconds

/**
 * Everything the page knows. Views call its methods and are drawn again after
 * each [show]. A scan, its photos and its answers live only in memory.
 */
export class Session {
  readonly api = new Api();
  private readonly mic = new Mic();
  private readonly voice = new Voice();

  locale = 'en-IN';
  config: Rec | null = null;
  problem: string | null = null;
  starting = false; // the server is taking a while to wake up
  triedCode = false;
  ready = false; // the code and the notices are settled, so scanning can start
  touring = false;
  helping = false;
  sheet: Sheet | null = null;

  stream: MediaStream | null = null;
  video: HTMLVideoElement | null = null;
  cameraDenied = false;
  hasTorch = false;
  torch = false;
  taking = false;

  crop: Photo | null = null;
  photos: Record<string, string> = {};
  result: Rec | null = null;
  busy = false;
  slow = false;
  adding = false;
  printed = true;
  people: Person[] = loadPeople();
  playing: string | null = null;
  loading: string | null = null;

  exchanges: Exchange[] = [];
  phase: AskPhase = 'idle';
  askProblem: string | null = null;
  pending: string | null = null;
  person: Person | null = null;
  level = 0;
  left = longestQuestion;
  canRetry = false;
  draft = '';

  private id = '';
  private token = '';
  private agreed = saved.get('agreed');
  private scan = 0; // counts up, so that late replies are dropped
  private cameraTurn = 0;
  private audioTurn = 0;
  private askTurn = 0;
  private opening = false;
  private lightNext = false;
  private connecting = false;
  private welcoming = false;
  private sheetDone?: (agreed: boolean) => void;
  private heldSince = 0;
  private micStarting?: Promise<void>;
  private clock = 0;
  private again?: () => Promise<void>;

  private version = 0;
  private readonly watchers = new Set<() => void>();
  readonly subscribe = (watcher: () => void) => {
    this.watchers.add(watcher);
    return () => this.watchers.delete(watcher);
  };
  readonly current = () => this.version;

  show(change?: Partial<Session>) {
    if (change) Object.assign(this, change);
    this.version++;
    for (const watcher of this.watchers) watcher();
  }

  tr = (key: string) => wording(this.locale, key);
  rows = (key: string): Rec[] => (this.result?.[key] as Rec[]) ?? [];
  offers = (list: string) => ((this.config?.[list] as string[]) ?? []).includes(this.locale);

  get offline() {
    return !this.config && this.problem !== null;
  }
  get hasAgreed() {
    return this.config !== null && this.agreed === this.config.noticeRevision;
  }
  get atCamera() {
    return !this.crop && (!this.result || this.adding);
  }
  /** The photo stays on screen until the server has read its text. */
  get beingRead() {
    return this.busy && this.result?.state === 'reading';
  }
  get settled() {
    return this.rows('pendingSections').length === 0;
  }
  get canAdd() {
    return this.rows('panels').length < (this.config?.maxPhotos ?? 6);
  }
  get canAsk() {
    return (
      !this.crop && !this.adding && !this.busy && this.problem !== 'expired' &&
      ['ready', 'partial'].includes(this.result?.state)
    );
  }
  /** Something the browser's back button can step out of. */
  get deep() {
    return !!(this.crop || this.result || this.adding || this.busy || this.helping || this.sheet);
  }

  // ---- Starting

  start() {
    const device = `${navigator.language.split('-')[0]}-IN`;
    const language = saved.get('language') ?? device;
    this.locale = language in languages ? language : 'en-IN';
    // A browser that was let in before opens on the camera, without waiting for
    // the server to wake up. Any other settles the code and the notices first.
    const code = saved.get('code');
    if (code !== null) {
      this.api.accessKey = code;
      this.ready = this.agreed !== null;
    }
    this.touring = saved.get('toured') === null;
    this.show();
    document.addEventListener('visibilitychange', () => this.visible());
    void this.openCamera();
    void this.connect();
  }

  private visible() {
    if (document.hidden) {
      this.releaseCamera();
      this.stopAudio();
      if (this.phase === 'listening') this.stopWaiting();
    } else {
      void this.openCamera();
    }
  }

  /**
   * Waits for the server, which the host stops when nobody has used it for a
   * while. Waking it takes up to a minute, so a slow start is not an error.
   */
  private async reachServer(): Promise<Rec> {
    const hint = setTimeout(() => this.show({ starting: true }), 1500);
    try {
      for (const until = Date.now() + 100_000; ; ) {
        try {
          return await this.api.capabilities();
        } catch (error) {
          if (!stillStarting(error) || Date.now() > until) throw error;
        }
        this.show({ starting: true });
        await pause(3000);
      }
    } finally {
      clearTimeout(hint);
      this.show({ starting: false });
    }
  }

  async connect() {
    if (this.connecting) return;
    this.connecting = true;
    try {
      const config = await this.reachServer();
      this.show({ config, problem: null });
      saved.set('code', this.api.accessKey);
      void this.welcome();
    } catch (error) {
      const problem = error instanceof ScanError ? error.code : 'unavailable';
      if (problem === 'access_required') {
        this.ready = false;
        saved.set('code', null);
      }
      this.show({ problem });
      this.releaseCamera();
    } finally {
      this.connecting = false;
    }
  }

  submitCode(code: string) {
    if (this.problem === 'access_required') {
      if (!code.trim()) return;
      this.api.accessKey = code.trim();
      this.triedCode = true;
    }
    void this.connect();
  }

  /** The walkthrough, then the code, then the notices, then the camera. */
  private async welcome() {
    if (this.touring || this.welcoming || !this.config) return;
    this.welcoming = true;
    if (!this.ready && !this.hasAgreed) await this.agree();
    this.welcoming = false;
    this.show({ ready: true });
    await this.openCamera();
  }

  endTour() {
    saved.set('toured', '1');
    this.show({ touring: false });
    void this.welcome();
    void this.openCamera();
  }

  openTour() {
    this.releaseCamera();
    this.show({ touring: true });
  }

  openHelp() {
    this.releaseCamera();
    this.stopAudio();
    this.show({ helping: true });
  }

  closeHelp() {
    this.show({ helping: false });
    void this.openCamera();
  }

  openSheet(sheet: Sheet) {
    this.show({ sheet });
  }

  closeSheet(agreed = false) {
    const done = this.sheetDone;
    this.sheetDone = undefined;
    this.show({ sheet: null });
    done?.(agreed);
  }

  /** Asked once, before anything is sent, and again only if the notices change. */
  private async agree(): Promise<boolean> {
    if (this.hasAgreed) return true;
    const revision = this.config!.noticeRevision as string;
    this.openSheet({ kind: 'agree' });
    if (!(await new Promise<boolean>((done) => (this.sheetDone = done)))) return false;
    this.agreed = revision;
    saved.set('agreed', revision);
    return true;
  }

  async choose(locale: string) {
    if (locale === this.locale || this.busy) return;
    const old = this.locale;
    this.show({ locale });
    if (this.result) {
      await this.change({ locale });
      if (this.problem) this.show({ locale: old });
    }
    saved.set('language', this.locale);
  }

  setPeople(people: Person[]) {
    savePeople(people);
    const person = people.find((p) => p.id === this.person?.id) ?? null;
    this.show({ people, person });
  }

  /** One step back. False when there is nothing to step out of. */
  back(): boolean {
    if (this.sheet) this.closeSheet();
    else if (this.touring) return false;
    else if (this.helping) this.closeHelp();
    else if (this.crop && !this.busy) this.retake();
    else if (this.adding && !this.busy) this.stopAdding();
    else if (this.busy || this.result) void this.reset();
    else return false;
    return true;
  }

  // ---- Camera

  async openCamera() {
    if (!this.ready || this.offline || this.opening || this.stream || document.hidden) return;
    if (this.touring || this.helping || !this.atCamera || this.busy) return;
    this.opening = true;
    const turn = this.cameraTurn;
    try {
      if (!navigator.mediaDevices) throw new Error('No camera on this page');
      const stream = await navigator.mediaDevices.getUserMedia({
        video: { facingMode: { ideal: 'environment' }, width: { ideal: 3840 }, height: { ideal: 2160 } },
      });
      if (turn !== this.cameraTurn) {
        for (const track of stream.getTracks()) track.stop();
        return;
      }
      const track = stream.getVideoTracks()[0];
      track.onended = () => {
        if (this.stream === stream) {
          this.releaseCamera();
          this.show({ cameraDenied: true });
        }
      };
      const abilities = track.getCapabilities?.() as Rec | undefined;
      this.show({ stream, cameraDenied: false, torch: false, hasTorch: !!abilities?.torch });
      if (this.lightNext && this.hasTorch) await this.toggleTorch();
      this.lightNext = false;
    } catch {
      if (turn === this.cameraTurn) this.show({ cameraDenied: true });
    } finally {
      this.opening = false;
      if (turn !== this.cameraTurn) void this.openCamera();
    }
  }

  releaseCamera() {
    this.cameraTurn++;
    for (const track of this.stream?.getTracks() ?? []) track.stop();
    if (this.stream) this.show({ stream: null, torch: false });
  }

  async toggleTorch() {
    try {
      const constraints = { advanced: [{ torch: !this.torch }] } as unknown as MediaTrackConstraints;
      await this.stream?.getVideoTracks()[0].applyConstraints(constraints);
      this.show({ torch: !this.torch });
    } catch {
      // Some phones have no light.
    }
  }

  get unclear() {
    return !!this.crop && (this.crop.edge > blurLimit || this.crop.light < darkLimit);
  }
  get dark() {
    return !!this.crop && this.crop.light < dimLimit;
  }

  private async take(work: () => Promise<Photo>) {
    if (this.taking || this.busy || !this.ready) return;
    const scan = this.scan;
    this.show({ taking: true, problem: null });
    try {
      const photo = await work();
      if (scan !== this.scan) return URL.revokeObjectURL(photo.url);
      this.show({ crop: photo });
      this.releaseCamera();
    } catch (error) {
      console.warn('Photo failed', error);
      if (scan === this.scan) {
        feel.failed();
        this.show({ problem: 'photo_error' });
      }
    } finally {
      this.show({ taking: false });
    }
  }

  capture() {
    const video = this.video;
    if (!video || !this.stream) return;
    void this.take(async () => {
      const photo = await photoFromVideo(video);
      feel.photoTaken();
      return photo;
    });
  }

  /** The scan icon takes the photo at the camera, and starts a new scan from anywhere else. */
  scanNow() {
    if (!this.atCamera) void this.reset();
    else if (this.stream) this.capture();
    else void this.openCamera();
  }

  choosePhoto(file: Blob) {
    if (this.atCamera) void this.take(() => photoFromFile(file));
  }

  async example() {
    await this.take(examplePhoto);
    await this.send();
  }

  retake(light = false) {
    this.lightNext = light;
    if (this.crop) URL.revokeObjectURL(this.crop.url);
    this.show({ crop: null, problem: null });
    void this.openCamera();
  }

  addSide() {
    this.stopAudio();
    this.show({ adding: true, problem: null });
    void this.openCamera();
  }

  stopAdding() {
    this.show({ adding: false, problem: null });
    this.releaseCamera();
  }

  // ---- Scanning

  async send() {
    const photo = this.crop;
    if (!photo || !this.config || this.busy) return;
    if (!(await this.agree()) || this.crop !== photo || this.busy) return;
    const scan = ++this.scan;
    this.show({ busy: true, slow: false, problem: null });
    const timer = setTimeout(() => scan === this.scan && this.show({ slow: true }), 5000);
    try {
      if (Date.now() - this.api.lastReply > 10 * 60000) {
        // The server may have stopped since. The photo is sent once it is up.
        await this.reachServer();
        if (scan !== this.scan) return;
      }
      const fields = { locale: this.locale, noticeRevision: this.config.noticeRevision };
      const reply = this.adding
        ? await this.api.upload(photo.blob, { ...fields, revision: this.result!.revision }, { id: this.id, token: this.token })
        : await this.api.upload(photo.blob, fields);
      if (scan !== this.scan) {
        if (reply.accessToken) void this.api.delete(reply.scanId, reply.accessToken).catch(() => {});
        return;
      }
      this.clearQuestions();
      this.id = reply.scanId;
      this.token = reply.accessToken ?? this.token;
      this.photos = { ...this.photos, [`p${Object.keys(this.photos).length + 1}`]: photo.url };
      this.show({ crop: null, adding: false });
      await this.poll(scan);
      if (scan === this.scan && this.settled) this.result?.state === 'failed' ? feel.failed() : feel.resultReady();
    } catch (error) {
      if (scan !== this.scan) return;
      if (error instanceof ScanError && error.code === 'policy_changed') await this.connect();
      if (scan === this.scan) {
        feel.failed();
        this.show({ problem: failure(error) });
      }
    } finally {
      clearTimeout(timer);
      if (scan === this.scan) this.show({ busy: false });
    }
  }

  private async poll(scan: number) {
    for (let count = 0; count < 120; count++) {
      const reply = await this.api.snapshot(this.id, this.token);
      if (scan !== this.scan) return;
      if (!this.result || reply.revision >= this.result.revision) {
        if (reply.state === 'translating' && this.result?.state !== 'translating') feel.labelRead();
        this.show({ result: reply });
      }
      if (!reply.pendingSections.length) return;
      await pause(650);
    }
    throw new ScanError('unavailable');
  }

  async change(update: Rec) {
    if (!this.result || this.busy) return;
    this.stopAudio();
    // A new amount keeps earlier answers, as they name their own amount.
    if (!('quantity' in update)) this.clearQuestions();
    const scan = ++this.scan;
    this.show({ busy: true, problem: null });
    try {
      const body = { revision: this.result.revision, ...update };
      const reply = await this.api.change(this.id, this.token, this.config!.noticeRevision, body);
      if (scan !== this.scan) return;
      this.show({ result: reply });
      if (reply.pendingSections.length) await this.poll(scan);
    } catch (error) {
      if (scan === this.scan) this.show({ problem: failure(error) });
    } finally {
      if (scan === this.scan) this.show({ busy: false });
    }
  }

  async showWholePack(pack: Rec) {
    feel.choice();
    await this.change({ quantity: pack.quantity, unit: pack.unit });
    if (!this.problem) this.show({ printed: false });
  }

  async reset() {
    const { id, token } = this;
    this.scan++;
    this.id = this.token = '';
    for (const url of Object.values(this.photos)) URL.revokeObjectURL(url);
    if (this.crop) URL.revokeObjectURL(this.crop.url);
    this.clearQuestions();
    this.stopAudio();
    this.show({
      result: null, crop: null, photos: {}, busy: false, adding: false, printed: true, problem: null, person: null,
    });
    void this.openCamera();
    // The server also forgets abandoned scans by itself.
    if (id) await this.api.delete(id, token).catch(() => {});
  }

  private request = (parts: Rec): Rec => ({
    noticeRevision: this.config!.noticeRevision,
    revision: this.result!.revision,
    locale: this.locale,
    ...parts,
  });

  async explain(item: Rec) {
    const scan = this.scan;
    try {
      const reply = await this.api.explain(this.id, this.token, this.request({ itemId: item.id }));
      if (scan === this.scan && reply.available) {
        this.openSheet({ kind: 'explain', name: item.translation ?? item.text, reply });
      }
    } catch (error) {
      if (scan === this.scan) this.show({ problem: failure(error) });
    }
  }

  showProof(ids: string[]) {
    this.openSheet({ kind: 'proof', facts: this.rows('facts').filter((fact) => ids.includes(fact.id)) });
  }

  // ---- Reading aloud

  stopAudio() {
    this.audioTurn++;
    this.voice.stop();
    if (this.playing || this.loading) this.show({ playing: null, loading: null });
  }

  /** Reads something aloud, or stops it. A second tap while it loads is ignored, as it would be paid for twice. */
  async listen(key: string, part: Rec) {
    if (this.loading === key) return;
    const same = this.playing === key;
    this.stopAudio();
    if (same) return;
    this.voice.unlock();
    const turn = this.audioTurn;
    this.show({ loading: key });
    try {
      const audio = await this.api.speech(this.id, this.token, this.request(part));
      if (turn !== this.audioTurn) return;
      await this.play(key, audio, turn);
      if (turn === this.audioTurn) this.show({ playing: null });
    } catch (error) {
      if (turn === this.audioTurn) this.show({ loading: null, playing: null, problem: failure(error) });
    }
  }

  private play(key: string, audio: Blob, turn: number) {
    return this.voice.play(audio, () => {
      if (turn === this.audioTurn) this.show({ loading: null, playing: key });
    });
  }

  /** The key facts in the order they are read. Null is a part on screen that cannot be spoken. */
  get keyFacts(): (Rec | null)[] {
    const all = this.rows('localizedSections');
    const parts = (kind: string) =>
      all
        .filter((row) => row.kind === kind && !isMissing(row))
        .map((row) => (row.playback === true ? { sectionId: row.id } : null));
    const packs = this.rows('packs');
    const stated = parts('declaration');
    return [
      ...(stated.length ? stated : [{ sectionId: 'allergens_unclear' }]),
      ...(this.rows('nutrients').length
        ? [{
            sectionId: 'nutrition',
            ...(packs.length === 1 && this.rows('packTotals').length
              ? { quantity: packs[0].quantity, unit: packs[0].unit }
              : {}),
          }]
        : []),
      ...['date', 'diet', 'ingredients', 'details'].flatMap(parts),
    ];
  }

  /**
   * Reads every key fact in turn, or stops. Each part is fetched while the one
   * before it plays. A part that fails is passed over, and the screen says so:
   * a listener must not take a skipped allergen statement for "none".
   */
  async readAll() {
    const key = 'all';
    if (this.loading === key || this.playing === key) return this.stopAudio();
    this.stopAudio();
    this.voice.unlock();
    const turn = this.audioTurn;
    const current = () => turn === this.audioTurn;
    this.show({ loading: key, problem: null });
    let skipped = false;
    const fetch = async (part: Rec | null) => {
      if (!part) return null;
      try {
        return await this.api.speech(this.id, this.token, this.request(part));
      } catch (error) {
        if (error instanceof ScanError && error.code === 'speech_unavailable') return null;
        throw error;
      }
    };
    try {
      const parts = this.keyFacts;
      let next = fetch(parts[0]);
      for (let i = 0; i < parts.length; i++) {
        const audio = await next;
        if (!current()) return;
        if (i + 1 < parts.length) {
          next = fetch(parts[i + 1]);
          next.catch(() => {}); // looked at in its own turn
        }
        if (!audio) {
          skipped = true;
          continue;
        }
        await this.play(key, audio, turn);
        if (!current()) return;
      }
      if (skipped) this.show({ problem: 'partSkipped' });
    } catch (error) {
      if (current()) this.show({ problem: failure(error) });
    } finally {
      if (current()) this.show({ loading: null, playing: null });
    }
  }

  // ---- Questions

  clearQuestions() {
    this.stopWaiting();
    this.again = undefined;
    this.show({ exchanges: [], askProblem: null, canRetry: false });
  }

  /** Cancels a recording or a pending answer. */
  stopWaiting() {
    this.askTurn++;
    clearInterval(this.clock);
    if (this.phase === 'listening') void this.stopMic();
    this.show({ phase: 'idle', pending: null });
  }

  private async stopMic() {
    await this.micStarting?.catch(() => {});
    await this.mic.cancel();
  }

  retry() {
    void this.again?.();
  }

  ask(text: string) {
    return this.question(text.trim(), { text: text.trim() });
  }

  suggest(key: string, shown: string) {
    this.stopAudio();
    return this.question(shown, { suggestion: key });
  }

  private async question(shown: string, input: Rec) {
    if (!shown || this.phase !== 'idle' || !this.canAsk) return;
    const turn = ++this.askTurn;
    const last = this.exchanges.at(-1)?.answer.answerId;
    this.show({ phase: 'answering', pending: shown, askProblem: null });
    try {
      const answer = await this.api.ask(this.id, this.token, this.request({
        ...input,
        ...(this.person && { profile: codesOf(this.person) }),
        ...('text' in input && last && { followsAnswerId: last }),
      }));
      if (turn !== this.askTurn) return;
      feel.answer();
      this.again = undefined;
      this.show({
        exchanges: [...this.exchanges, { question: shown, answer }], pending: null, phase: 'idle', canRetry: false,
      });
    } catch (error) {
      if (turn !== this.askTurn) return;
      feel.failed();
      const askProblem =
        failure(error) === 'expired' ? 'expired'
        : error instanceof ScanError && error.code === 'question_limit' ? 'askLimit'
        : 'askFailed';
      this.again = askProblem === 'askFailed' ? () => this.question(shown, input) : undefined;
      this.show({
        phase: 'idle', askProblem, canRetry: !!this.again,
        ...(askProblem === 'expired' && { problem: 'expired', pending: null }),
      });
    }
  }

  /** The browser asks for the microphone at the first press. The shopper then presses again to talk. */
  async listenToQuestion() {
    if (this.phase !== 'idle') return;
    this.stopAudio();
    const turn = ++this.askTurn;
    if (!(await this.mic.ready())) {
      const allowed = await this.mic.request();
      this.show({ askProblem: allowed ? 'holdToTalk' : 'micBlocked' });
      return;
    }
    if (turn !== this.askTurn) return;
    this.heldSince = Date.now();
    this.show({ phase: 'listening', askProblem: null, pending: null, left: longestQuestion, level: 0 });
    feel.listening();
    this.micStarting = this.mic.start((level) => this.show({ level }));
    try {
      await this.micStarting;
    } catch {
      await this.mic.cancel();
      if (turn === this.askTurn) this.show({ phase: 'idle', askProblem: 'micBlocked' });
      return;
    }
    if (turn !== this.askTurn || (this.phase as AskPhase) !== 'listening') return;
    this.clock = window.setInterval(() => {
      this.show({ left: this.left - 1 });
      if (this.left <= 0) void this.finishQuestion();
    }, 1000);
  }

  async finishQuestion() {
    if (this.phase !== 'listening') {
      if (this.phase === 'idle') this.askTurn++; // released before the microphone was ready
      return;
    }
    clearInterval(this.clock);
    if (Date.now() - this.heldSince < 500) {
      this.stopWaiting();
      this.show({ askProblem: 'holdToTalk' });
      return;
    }
    const turn = ++this.askTurn;
    feel.sent();
    this.show({ phase: 'hearing' });
    try {
      await this.micStarting;
      const audio = await this.mic.stop();
      if (turn !== this.askTurn) return;
      const reply = await this.api.transcribe(this.id, this.token, this.request({}), audio);
      if (turn !== this.askTurn) return;
      this.show({ phase: 'idle' });
      await this.ask(reply.transcript);
    } catch (error) {
      if (turn !== this.askTurn) return;
      feel.failed();
      this.again = undefined;
      this.show({
        phase: 'idle', canRetry: false,
        askProblem: error instanceof ScanError && error.code === 'speech_not_heard' ? 'notHeard' : 'askFailed',
      });
    }
  }

}
