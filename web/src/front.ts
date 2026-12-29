import './front.css';

// The free server sleeps when nobody uses it. Waking it takes up to a minute,
// so it starts while the visitor is still reading. Nothing about them is sent.
void fetch('/health').catch(() => {});
