import {createRoot} from 'react-dom/client';
import {registerSW} from 'virtual:pwa-register';
import App from './App.tsx';
import './index.css';

// Register the auto-updating Voltare PWA service worker
registerSW({immediate: true});

createRoot(document.getElementById('root')!).render(<App />);
