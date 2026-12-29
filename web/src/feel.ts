/**
 * Vibration signals, on phones whose browser has them. They mark steps such as
 * a photo taken, and never say anything about the food.
 */
const buzz = (pattern: number | number[]) => {
  try {
    navigator.vibrate?.(pattern);
  } catch {
    // Not on this device.
  }
};

export const feel = {
  press: () => buzz(12),
  choice: () => buzz(10),
  photoTaken: () => buzz([25, 50, 35]),
  labelRead: () => buzz([20, 60, 20]),
  resultReady: () => buzz([15, 40, 25, 40, 60]),
  failed: () => buzz([60, 70, 60]),
  listening: () => buzz(30),
  sent: () => buzz([15, 40, 15]),
  answer: () => buzz([20, 50, 35]),
  notch: () => buzz(6),
  notchMajor: () => buzz(14),
  notchEnd: () => buzz(28),
};
