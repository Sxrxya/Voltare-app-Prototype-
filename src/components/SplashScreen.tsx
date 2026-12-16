import React, { useEffect } from 'react';
import { motion } from 'motion/react';
import { VoltareWingedLogo } from './VoltareBrand';

interface SplashScreenProps {
  onComplete: () => void;
}

export function SplashScreen({ onComplete }: SplashScreenProps) {
  useEffect(() => {
    const timer = window.setTimeout(onComplete, 1050);
    return () => window.clearTimeout(timer);
  }, [onComplete]);

  return (
    <div
      className="min-h-screen w-full flex flex-col items-center justify-between px-6 py-12 text-white"
      style={{
        background: 'radial-gradient(circle at 50% 34%, #881F33 0%, #74182A 54%, #540F1D 100%)',
      }}
    >
      <div />
      <motion.div
        initial={{ opacity: 0, y: 12, scale: 0.96 }}
        animate={{ opacity: 1, y: 0, scale: 1 }}
        transition={{ duration: 0.55, ease: [0.16, 1, 0.3, 1] }}
        className="flex flex-col items-center text-center"
      >
        <VoltareWingedLogo className="w-28 h-21 mb-4" lightOnMaroon />
        <h1 className="font-serif-brand text-4xl sm:text-5xl font-bold tracking-[0.18em] text-white">
          VOLTARE
        </h1>
        <p className="font-serif-brand italic text-lg text-white/85 tracking-wide mt-1">
          Talent, Elevated
        </p>
      </motion.div>

      <div className="flex flex-col items-center gap-3">
        <div className="w-6 h-6 rounded-full border-2 border-white/25 border-t-white animate-spin" />
        <button
          type="button"
          onClick={onComplete}
          className="text-xs font-medium text-white/75 hover:text-white transition-colors px-3 py-1.5"
        >
          Continue
        </button>
      </div>
    </div>
  );
}
