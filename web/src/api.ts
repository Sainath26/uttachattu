export type Rec = Record<string, any>;

export class ScanError extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

export function newId(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(18));
  return btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_');
}

/** The server forgets a scan after ten minutes. */
export const failure = (error: unknown) =>
  error instanceof ScanError && ['expired', 'scan_access_required'].includes(error.code) ? 'expired' : 'unavailable';

const timedOut = (error: unknown) => error instanceof DOMException && error.name === 'TimeoutError';

/**
 * The host stops an unused server. Until it is running again, calls time out
 * or get the host's own error page.
 */
export const stillStarting = (error: unknown) =>
  timedOut(error) || (error instanceof ScanError && error.code === 'starting');

export const pause = (ms: number) => new Promise<void>((done) => setTimeout(done, ms));

export class Api {
  private readonly clientId = newId();
  accessKey = '';
  /** When the server last answered. After a long gap it may have stopped. */
  lastReply = 0;

  private headers(token?: string): Record<string, string> {
    return {
      ...(token && { Authorization: `Bearer ${token}` }),
      ...(this.accessKey && { 'X-Demo-Key': this.accessKey }),
    };
  }

  private fetch(path: string, seconds: number, init: RequestInit, token?: string) {
    return fetch(`/v1/${path}`, {
      ...init,
      headers: { ...this.headers(token), ...init.headers },
      signal: AbortSignal.timeout(seconds * 1000),
    });
  }

  private async read(response: Response): Promise<Rec> {
    let data: Rec;
    try {
      data = await response.json();
    } catch (error) {
      if (timedOut(error)) throw error;
      throw new ScanError(response.status >= 500 ? 'starting' : 'unavailable');
    }
    this.lastReply = Date.now();
    if (!response.ok) throw new ScanError(typeof data.code === 'string' ? data.code : 'unavailable');
    return data;
  }

  private async send(method: string, path: string, token: string, body: Rec, seconds = 15, headers = {}) {
    return this.fetch(
      path,
      seconds,
      {
        method,
        headers: { 'Content-Type': 'application/json', ...headers },
        body: JSON.stringify({ requestId: newId(), ...body }),
      },
      token,
    );
  }

  async capabilities() {
    return this.read(await this.fetch('capabilities', 15, {}));
  }

  async upload(photo: Blob, fields: Rec, scan?: { id: string; token: string }) {
    // The same ID each time, so that a photo which did arrive counts once.
    const form = new FormData();
    for (const [key, value] of Object.entries({ ...fields, requestId: newId(), clientId: this.clientId })) {
      form.set(key, String(value));
    }
    form.set('photo', photo, 'label.jpg');
    const path = scan ? `scans/${scan.id}/panels` : 'scans';
    const go = async () => this.read(await this.fetch(path, 40, { method: 'POST', body: form }, scan?.token));
    try {
      return await go();
    } catch (error) {
      if (!(error instanceof TypeError)) throw error;
      // The signal is often weak inside a shop.
      await pause(1000);
      return go();
    }
  }

  async snapshot(id: string, token: string) {
    return this.read(await this.fetch(`scans/${id}`, 15, {}, token));
  }

  async change(id: string, token: string, notice: string, body: Rec) {
    return this.read(await this.send('PATCH', `scans/${id}`, token, body, 15, { 'X-Notice-Revision': notice }));
  }

  async explain(id: string, token: string, body: Rec) {
    return this.read(await this.send('POST', `scans/${id}/explanations`, token, body));
  }

  async ask(id: string, token: string, body: Rec) {
    return this.read(await this.send('POST', `scans/${id}/questions`, token, body));
  }

  async transcribe(id: string, token: string, fields: Rec, wav: Blob) {
    const form = new FormData();
    for (const [key, value] of Object.entries({ ...fields, requestId: newId() })) form.set(key, String(value));
    form.set('audio', wav, 'question.wav');
    return this.read(await this.fetch(`scans/${id}/transcriptions`, 15, { method: 'POST', body: form }, token));
  }

  async speech(id: string, token: string, body: Rec): Promise<Blob> {
    const response = await this.send('POST', `scans/${id}/speech`, token, body);
    if (!response.ok) await this.read(response);
    return response.blob();
  }

  async delete(id: string, token: string) {
    await this.fetch(`scans/${id}`, 3, { method: 'DELETE' }, token);
  }
}
