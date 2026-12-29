/** Reads answers aloud, and records one spoken question. Both stay in memory. */

const rate = 16000;

export function wavFile(samples: Float32Array): Blob {
  const data = new DataView(new ArrayBuffer(44 + samples.length * 2));
  const text = (at: number, value: string) => {
    for (let i = 0; i < 4; i++) data.setUint8(at + i, value.charCodeAt(i));
  };
  text(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, true);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, true);
  data.setUint16(20, 1, true);
  data.setUint16(22, 1, true);
  data.setUint32(24, rate, true);
  data.setUint32(28, rate * 2, true);
  data.setUint16(32, 2, true);
  data.setUint16(34, 16, true);
  text(36, 'data');
  data.setUint32(40, samples.length * 2, true);
  samples.forEach((value, i) => {
    data.setInt16(44 + i * 2, Math.max(-1, Math.min(1, value)) * 32767, true);
  });
  return new Blob([data.buffer as ArrayBuffer], { type: 'audio/wav' });
}

export class Mic {
  private stream?: MediaStream;
  private sound?: AudioContext;
  private heard: Float32Array[] = [];
  private granted = false;

  /** Whether recording can start without the browser asking first. */
  async ready(): Promise<boolean> {
    if (this.granted) return true;
    try {
      const state = await navigator.permissions.query({ name: 'microphone' as PermissionName });
      return state.state === 'granted';
    } catch {
      return false;
    }
  }

  /** Lets the browser ask, and stops at once. */
  async request(): Promise<boolean> {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      for (const track of stream.getTracks()) track.stop();
      this.granted = true;
    } catch {
      this.granted = false;
    }
    return this.granted;
  }

  async start(onLevel: (level: number) => void) {
    this.heard = [];
    this.stream = await navigator.mediaDevices.getUserMedia({
      audio: { channelCount: 1, noiseSuppression: true, echoCancellation: true },
    });
    this.granted = true;
    const sound = new AudioContext();
    this.sound = sound;
    await sound.resume();
    await sound.audioWorklet.addModule('/recorder.js');
    const recorder = new AudioWorkletNode(sound, 'recorder');
    let peak = 0;
    let parts = 0;
    recorder.port.onmessage = ({ data }: MessageEvent<Float32Array>) => {
      this.heard.push(data);
      for (const value of data) peak = Math.max(peak, Math.abs(value));
      if (++parts % 24) return;
      onLevel(Math.min(1, peak * 2.7));
      peak = 0;
    };
    // The recorder gives out silence. Without this link, nothing asks it to run.
    sound.createMediaStreamSource(this.stream).connect(recorder).connect(sound.destination);
  }

  async stop(): Promise<Blob> {
    const from = this.sound?.sampleRate ?? rate;
    const parts = this.heard;
    await this.cancel();
    const length = parts.reduce((sum, part) => sum + part.length, 0);
    if (!length) return wavFile(new Float32Array(0));
    const take = Math.min(Math.ceil((length * rate) / from), rate * 15);
    const lower = new OfflineAudioContext(1, take, rate);
    const buffer = lower.createBuffer(1, length, from);
    let at = 0;
    for (const part of parts) {
      buffer.copyToChannel(part as Float32Array<ArrayBuffer>, 0, at);
      at += part.length;
    }
    const source = lower.createBufferSource();
    source.buffer = buffer;
    source.connect(lower.destination);
    source.start();
    return wavFile((await lower.startRendering()).getChannelData(0));
  }

  async cancel() {
    for (const track of this.stream?.getTracks() ?? []) track.stop();
    this.stream = undefined;
    this.heard = [];
    const sound = this.sound;
    this.sound = undefined;
    await sound?.close().catch(() => {});
  }
}

export class Voice {
  private readonly player = new Audio();
  private done?: () => void;
  private readonly silence = URL.createObjectURL(wavFile(new Float32Array(160)));

  /** Safari lets a page play sound later only if it plays some during the tap. */
  unlock() {
    this.player.src = this.silence;
    void this.player.play().catch(() => {});
  }

  /** Completes when the audio has ended or was stopped. */
  async play(audio: Blob, onStart: () => void) {
    this.stop();
    const url = URL.createObjectURL(audio);
    const ended = new Promise<void>((done, failed) => {
      this.done = done;
      this.player.onended = () => done();
      this.player.onerror = () => failed(new Error('audio'));
    });
    try {
      this.player.src = url;
      await Promise.race([this.player.play(), ended]);
      onStart();
      await ended;
    } catch (error) {
      if (!(error instanceof DOMException && error.name === 'AbortError')) throw error;
    } finally {
      URL.revokeObjectURL(url);
    }
  }

  stop() {
    this.player.onended = this.player.onerror = null;
    this.player.pause();
    this.done?.();
    this.done = undefined;
  }
}
