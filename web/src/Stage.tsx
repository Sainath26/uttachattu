import {
  ArrowRight, Camera, CameraOff, CloudMoon, Flashlight, Images, RotateCcw, ScanSearch, Zap, ZapOff,
} from 'lucide-react';
import { useEffect, useRef, useState, type ChangeEvent, type DragEvent } from 'react';
import { Failure } from './App';
import { feel } from './feel';
import { Notice, Progress, Spinner, type View, Waking } from './ui';

/** The dark screen with the camera, and then with the photo waiting to be sent. */
export function Stage({ s }: View) {
  const [over, setOver] = useState(false);
  const drop = (event: DragEvent) => {
    event.preventDefault();
    setOver(false);
    const file = event.dataTransfer.files[0];
    if (file?.type.startsWith('image/')) s.choosePhoto(file);
  };
  return (
    <main
      className="stage"
      onDragOver={(event) => {
        event.preventDefault();
        setOver(s.atCamera && !s.busy);
      }}
      onDragLeave={(event) => event.currentTarget.contains(event.relatedTarget as Node) || setOver(false)}
      onDrop={drop}
    >
      <Failure s={s} />
      {s.starting && !s.busy && <Waking text={s.tr('starting')} />}
      {s.atCamera && !s.busy ? <Viewfinder s={s} /> : <Review s={s} />}
      {over && <div className="drop"><Images size={40} aria-hidden />{s.tr('dropHere')}</div>}
    </main>
  );
}

function PhotoPicker({ s, className, children }: View & { className: string; children: React.ReactNode }) {
  const pick = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (file) s.choosePhoto(file);
  };
  return (
    <label className={className} title={s.tr('gallery')}>
      <input type="file" accept="image/*" onChange={pick} disabled={s.taking} aria-label={s.tr('gallery')} />
      {children}
    </label>
  );
}

function Viewfinder({ s }: View) {
  const video = useRef<HTMLVideoElement>(null);
  const [shape, setShape] = useState('3 / 4');
  const live = !!s.stream;
  const denied = s.cameraDenied && !live;
  useEffect(() => {
    if (!video.current) return;
    s.video = video.current;
    video.current.srcObject = s.stream;
    if (s.stream) void video.current.play().catch(() => {});
    return () => {
      s.video = null;
    };
  }, [s, s.stream]);
  const measure = () => {
    const now = video.current;
    if (now?.videoWidth) setShape(`${now.videoWidth} / ${now.videoHeight}`);
  };
  return (
    <>
      <div className="stage-title">
        <h1>{s.tr('capture')}</h1>
        <p>{s.tr('guide')}</p>
      </div>
      <div className="picture">
        {denied ? (
          <div className="denied">
            <Notice kind="unclear" icon={CameraOff} text={s.tr('cameraError')} />
            <PhotoPicker s={s} className="button wide mango">
              <Images size={20} aria-hidden />{s.tr('gallery')}
            </PhotoPicker>
            <button className="button outline light wide" onClick={() => void s.openCamera()}>{s.tr('tryAgain')}</button>
          </div>
        ) : (
          // The whole frame is shown, so the corners mark what is really kept.
          <div className="frame" style={{ aspectRatio: shape, ['--shape' as string]: shape }}>
            <video ref={video} muted playsInline onLoadedMetadata={measure} onResize={measure} aria-hidden />
            {live ? <div className="corners" aria-hidden><i /><i /><i /><i /></div> : <Camera size={48} aria-hidden />}
          </div>
        )}
      </div>
      <div className="controls">
        {!denied && (
          <div className="shutter-row">
            {s.hasTorch ? (
              <button
                className={s.torch ? 'stage-button on' : 'stage-button'}
                onClick={() => void s.toggleTorch()}
                aria-label={s.tr(s.torch ? 'torchOff' : 'torchOn')}
                title={s.tr(s.torch ? 'torchOff' : 'torchOn')}
              >
                {s.torch ? <Zap size={24} /> : <ZapOff size={24} />}
              </button>
            ) : (
              <span className="stage-gap" />
            )}
            <button className="shutter" disabled={!live || s.taking} onPointerDown={() => feel.press()} onClick={() => s.capture()}>
              <span>{s.taking ? <Spinner size={30} /> : <Camera size={30} aria-hidden />}</span>
              {s.tr('captureAction')}
            </button>
            <PhotoPicker s={s} className="stage-button"><Images size={24} aria-hidden /></PhotoPicker>
          </div>
        )}
        {s.config?.fixture && !s.adding && (
          <button className="link light" onClick={() => void s.example()}>{s.tr('fixture')}</button>
        )}
        {s.adding && <button className="link light" onClick={() => s.stopAdding()}>{s.tr('cancel')}</button>}
      </div>
    </>
  );
}

function Review({ s }: View) {
  const url = s.crop?.url ?? Object.values(s.photos).at(-1);
  const waiting = s.starting ? 'starting' : s.slow ? 'waiting' : 'reading';
  return (
    <>
      {s.unclear && !s.busy && (
        <Notice kind="unclear" icon={s.dark ? CloudMoon : ScanSearch} text={s.tr(s.dark ? 'dark' : 'blurry')} />
      )}
      <div className="picture">
        {url && (
          <div className="shot">
            <img src={url} alt="" />
            {s.busy && <div className="sweep" aria-hidden />}
          </div>
        )}
      </div>
      <div className="controls">
        {s.busy ? (
          <div className="reading">
            <p role="status">{s.tr(waiting)}</p>
            <Progress />
          </div>
        ) : (
          <div className="choices">
            {s.unclear ? (
              <>
                <button className="button mango" onClick={() => s.retake(s.dark)}>
                  {s.dark ? <Flashlight size={20} aria-hidden /> : <RotateCcw size={20} aria-hidden />}
                  {s.tr(s.dark ? 'retakeLight' : 'retake')}
                </button>
                <button className="button outline light" onClick={() => void s.send()} disabled={!s.config}>
                  {s.tr('sendAnyway')}<ArrowRight size={20} aria-hidden />
                </button>
              </>
            ) : (
              <>
                <button className="button mango" onClick={() => void s.send()} disabled={!s.config}>
                  {s.tr('send')}<ArrowRight size={20} aria-hidden />
                </button>
                <button className="button outline light" onClick={() => s.retake()}>
                  <RotateCcw size={20} aria-hidden />{s.tr('retake')}
                </button>
              </>
            )}
          </div>
        )}
      </div>
    </>
  );
}
