// Passes microphone sound to the page, where it stays in memory.
class Recorder extends AudioWorkletProcessor {
  process(inputs) {
    const sound = inputs[0][0];
    if (sound) this.port.postMessage(sound.slice());
    return true;
  }
}
registerProcessor('recorder', Recorder);
