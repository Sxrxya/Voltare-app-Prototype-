import React, { useState } from 'react';
import { Download, Smartphone, Share, PlusSquare, WifiOff, X } from 'lucide-react';
import { usePWAInstall } from '../hooks/usePWAInstall';
import { useOnlineStatus } from '../hooks/useOnlineStatus';

interface PWAInstallButtonProps {
  /** 'maroon' for light surfaces (sidebar/auth), 'light' for maroon mobile headers */
  variant?: 'maroon' | 'light' | 'sidebar';
}

export function PWAInstallButton({ variant = 'maroon' }: PWAInstallButtonProps) {
  const { isInstallable, isInstalled, isIOS, install } = usePWAInstall();
  const [showGuide, setShowGuide] = useState(false);

  // Automatically hide once running as an installed standalone PWA
  if (isInstalled) {
    return null;
  }

  // Only show when native prompt is available OR on iOS Safari where guided install applies
  if (!isInstallable && !isIOS) {
    return null;
  }

  const buttonClasses =
    variant === 'light'
      ? 'min-h-[36px] px-3 rounded-full bg-white/15 hover:bg-white/25 text-white text-xs font-semibold inline-flex items-center gap-1.5 whitespace-nowrap shrink-0 transition-colors cursor-pointer'
      : variant === 'sidebar'
        ? 'w-full min-h-[40px] px-3 rounded-lg bg-[#F3E7E9] hover:bg-[#74182A] text-[#74182A] hover:text-white text-xs font-bold inline-flex items-center justify-center gap-2 whitespace-nowrap transition-colors cursor-pointer'
        : 'min-h-[40px] px-4 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-xs font-bold inline-flex items-center gap-1.5 whitespace-nowrap shrink-0 transition-colors cursor-pointer';

  async function handleClick() {
    if (isInstallable) {
      await install();
    } else if (isIOS) {
      setShowGuide(true);
    }
  }

  return (
    <>
      <button type="button" onClick={handleClick} className={buttonClasses}>
        {isInstallable ? (
          <>
            <Download className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
            <span>Install App</span>
          </>
        ) : (
          <>
            <Smartphone className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
            <span>Install on iOS</span>
          </>
        )}
      </button>

      {showGuide && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/50 backdrop-blur-[2px]"
          role="dialog"
          aria-modal="true"
          aria-label="Install VOLTARE on iOS"
        >
          <div className="w-full max-w-sm bg-white rounded-2xl border border-[#E9E1DE] p-6 space-y-4 text-[#1E181A]">
            <div className="flex items-start justify-between gap-3">
              <div>
                <h3 className="text-base font-extrabold">Install VOLTARE on iPhone</h3>
                <p className="text-xs text-[#6D6063] mt-0.5">
                  Add VOLTARE to your Home Screen for full-screen launch and offline job browsing.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setShowGuide(false)}
                aria-label="Close install instructions"
                className="min-w-[36px] min-h-[36px] flex items-center justify-center rounded-lg text-[#6D6063] hover:bg-[#F8F4F0]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <ol className="space-y-3 text-xs text-[#1E181A] border-y border-[#F0E8E5] py-4">
              <li className="flex items-start gap-3">
                <Share className="w-4 h-4 text-[#74182A] shrink-0 mt-0.5" aria-hidden="true" />
                <span>
                  1. Tap the <strong>Share</strong> icon in your Safari toolbar.
                </span>
              </li>
              <li className="flex items-start gap-3">
                <PlusSquare className="w-4 h-4 text-[#74182A] shrink-0 mt-0.5" aria-hidden="true" />
                <span>
                  2. Scroll down and tap <strong>Add to Home Screen</strong>, then confirm{' '}
                  <strong>Add</strong>.
                </span>
              </li>
            </ol>

            <button
              type="button"
              onClick={() => setShowGuide(false)}
              className="w-full h-11 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-xs font-bold cursor-pointer"
            >
              Got It
            </button>
          </div>
        </div>
      )}
    </>
  );
}

export function OfflineIndicator() {
  const isOnline = useOnlineStatus();

  if (isOnline) return null;

  return (
    <div
      role="status"
      aria-live="polite"
      className="fixed bottom-20 lg:bottom-5 left-4 right-4 sm:right-auto z-50 flex items-center gap-2.5 rounded-xl bg-[#9A6300] text-white px-4 py-2.5 text-xs font-semibold shadow-lg"
    >
      <WifiOff className="w-4 h-4 shrink-0" aria-hidden="true" />
      <span>Offline Mode — Showing cached job listings. Actions require internet.</span>
    </div>
  );
}
