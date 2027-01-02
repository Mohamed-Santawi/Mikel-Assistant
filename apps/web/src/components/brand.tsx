import { Plane } from 'lucide-react';

/** The Early Arrive wordmark, set like the banner: two stacked words, an orange tick, a route line. */
export function Wordmark({ tone = 'dark' }: { tone?: 'dark' | 'light' }) {
  const ink = tone === 'light' ? 'text-sand' : 'text-navy';
  return (
    <div className={`select-none ${ink}`} dir="ltr" aria-label="Early Arrive">
      <div className="flex items-start gap-1.5">
        <span className="mt-[7px] h-[3px] w-2.5 bg-orange" />
        <div className="text-[17px] font-bold leading-[1.05] tracking-[0.18em]">
          <div>EARLY</div>
          <div className="flex items-center gap-2">
            ARRIVE
            <span className="h-[2px] w-10 rounded bg-orange" />
          </div>
        </div>
      </div>
      <div className={`mt-1.5 text-[11px] tracking-normal ${tone === 'light' ? 'text-sand/55' : 'text-navy-700'}`} dir="rtl">
        الوصول المبكر للخدمات اللوجستية
      </div>
    </div>
  );
}

/**
 * The banner's route line: straight (air/road) then a wave (sea), with a plane crossing it.
 * Drawn right-to-left for the Arabic layout.
 */
export function RouteLine({ className = '' }: { className?: string }) {
  return (
    <div className={`relative h-8 ${className}`} aria-hidden>
      <svg viewBox="0 0 600 32" preserveAspectRatio="none" className="absolute inset-0 h-full w-full">
        <path
          d="M600 20 H250"
          stroke="var(--color-orange)"
          strokeWidth="2.5"
          fill="none"
          strokeDasharray="10 6"
          className="animate-dash"
          vectorEffect="non-scaling-stroke"
        />
        <path
          d="M250 20 q7 -9 14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0 t14 0"
          transform="translate(-238 0)"
          stroke="var(--color-orange)"
          strokeWidth="2.5"
          fill="none"
          vectorEffect="non-scaling-stroke"
        />
      </svg>
      {/* Plane travels along the straight segment (right 0% → 58%) */}
      <div className="absolute inset-y-0 right-0 w-[58%]">
        <div className="absolute top-[3px] animate-fly" style={{ insetInlineStart: 0 }}>
          <Plane size={20} className="-rotate-[135deg] fill-navy text-navy" strokeWidth={1.5} />
        </div>
      </div>
    </div>
  );
}
