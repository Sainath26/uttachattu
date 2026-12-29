import { ScanError } from './api';

/** Longest side of an uploaded photo. Small print needs the detail. */
const longSide = 2400;
const maxBytes = 4 * 1024 * 1024;

/**
 * Measured on synthetic labels in the Android app: above this, small print is
 * hard to read, and below these average lights it is dim or lost.
 */
export const blurLimit = 5.8;
export const dimLimit = 70;
export const darkLimit = 20;

export interface Photo {
  blob: Blob;
  url: string;
  /** How many pixels an edge takes from light to dark. 0 when there is too little print to tell. */
  edge: number;
  /** Average light, from 0 to 255. */
  light: number;
}

export function lightIn({ data, width, height }: ImageData): number {
  let total = 0;
  let count = 0;
  for (let y = 0; y < height; y += 16) {
    for (let x = 0; x < width; x += 16) {
      const at = (y * width + x) * 4;
      total += (data[at] * 299 + data[at + 1] * 587 + data[at + 2] * 114) / 1000;
      count++;
    }
  }
  return count ? total / count : 255;
}

/** The worse of the two directions, because a shaken photo is blurred in only one. */
export function edgeWidth({ data, width, height }: ImageData): number {
  const light = new Uint8Array(width * height);
  for (let i = 0; i < light.length; i++) {
    light[i] = (data[i * 4] * 299 + data[i * 4 + 1] * 587 + data[i * 4 + 2] * 114) / 1000;
  }
  return Math.max(along(light, height, width, width, 1), along(light, width, height, 1, width));
}

function along(light: Uint8Array, lines: number, length: number, line: number, step: number): number {
  const reach = 10;
  if (length <= 2 * reach) return 0;
  const scan = (found: (start: number, change: number) => void) => {
    for (let row = 0; row < lines; row += 3) {
      for (let x = 0; x + 2 * reach < length; x += 2) {
        const start = row * line + x * step;
        found(start, Math.abs(light[start + 2 * reach * step] - light[start]));
      }
    }
  };
  // Only strong edges count, so paper grain and shadows are left out.
  const changes = new Array<number>(256).fill(0);
  let total = 0;
  scan((_, change) => {
    changes[change]++;
    total++;
  });
  let strongest = 255;
  for (let seen = changes[255]; strongest > 0 && seen < total * 0.01; ) seen += changes[--strongest];
  const limit = Math.max(24, Math.floor(strongest / 2));

  const widths = new Array<number>(1024).fill(0); // in tenths of a pixel
  let edges = 0;
  scan((start, change) => {
    if (change < limit) return;
    let steepest = 1;
    for (let i = 1; i < 2 * reach; i++) {
      const here = start + i * step;
      steepest = Math.max(steepest, Math.abs(light[here + step] - light[here - step]));
    }
    widths[Math.min(1023, Math.floor((change * 20) / steepest))]++;
    edges++;
  });
  if (edges < 500) return 0;
  let middle = 0;
  for (let seen = widths[0]; seen < edges / 2; ) seen += widths[++middle];
  return middle / 10;
}

/** The photo with the sharpest print. One without any print never wins. */
export const sharpest = <T extends { edge: number }>(photos: T[]): T =>
  photos.reduce((best, next) => {
    if (next.edge === 0) return best;
    return best.edge === 0 || next.edge < best.edge ? next : best;
  });

/**
 * Drawing leaves out the location and other details stored in a file. [keep]
 * is the middle part to use, as marked by the corners on the camera screen.
 */
function draw(source: CanvasImageSource, width: number, height: number, keep: number) {
  const wide = width * keep;
  const high = height * keep;
  const scale = Math.min(1, longSide / Math.max(wide, high));
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(wide * scale));
  canvas.height = Math.max(1, Math.round(high * scale));
  const paper = canvas.getContext('2d', { willReadFrequently: true })!;
  paper.imageSmoothingQuality = 'high';
  paper.fillStyle = 'white';
  paper.fillRect(0, 0, canvas.width, canvas.height);
  paper.drawImage(source, (width - wide) / 2, (height - high) / 2, wide, high, 0, 0, canvas.width, canvas.height);
  const pixels = paper.getImageData(0, 0, canvas.width, canvas.height);
  return { canvas, edge: edgeWidth(pixels), light: lightIn(pixels) };
}

async function pack({ canvas, edge, light }: ReturnType<typeof draw>): Promise<Photo> {
  for (const quality of [0.91, 0.8, 0.65]) {
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', quality));
    if (!blob) throw new ScanError('invalid_jpeg');
    if (blob.size <= maxBytes) return { blob, url: URL.createObjectURL(blob), edge, light };
  }
  throw new ScanError('image_too_large');
}

/** A chosen photo is kept whole, because no corners were shown for it. */
export async function photoFromFile(file: Blob): Promise<Photo> {
  const picture = await createImageBitmap(file, { imageOrientation: 'from-image' });
  try {
    return await pack(draw(picture, picture.width, picture.height, 1));
  } finally {
    picture.close();
  }
}

/** Three pictures in a row, because a hand rarely shakes the same way twice. */
export async function photoFromVideo(video: HTMLVideoElement): Promise<Photo> {
  const shots = [];
  for (let i = 0; i < 3; i++) {
    if (i) await new Promise((done) => setTimeout(done, 110));
    if (!video.videoWidth) throw new ScanError('camera_error');
    shots.push(draw(video, video.videoWidth, video.videoHeight, 0.9));
  }
  return pack(sharpest(shots));
}

export async function examplePhoto(): Promise<Photo> {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 32;
  const paper = canvas.getContext('2d')!;
  paper.fillStyle = '#e8f4e1';
  paper.fillRect(0, 0, 32, 32);
  return pack({ canvas, edge: 0, light: 255 });
}
