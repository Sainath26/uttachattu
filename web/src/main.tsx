import '@fontsource/anek-latin/400.css';
import '@fontsource/anek-latin/600.css';
import '@fontsource/anek-latin/700.css';
import '@fontsource/anek-tamil/400.css';
import '@fontsource/anek-tamil/600.css';
import '@fontsource/anek-telugu/400.css';
import '@fontsource/anek-telugu/600.css';
import '@fontsource/anek-devanagari/400.css';
import '@fontsource/anek-devanagari/600.css';
import '@fontsource/anek-kannada/400.css';
import '@fontsource/anek-kannada/600.css';
import './style.css';
import { createRoot } from 'react-dom/client';
import { App } from './App';
import { Session } from './session';

const session = new Session();
session.start();
createRoot(document.getElementById('root')!).render(<App s={session} />);
