import { Wordmark, RouteLine } from '@/components/brand';

export function AuthShell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="grid min-h-screen bg-sand lg:grid-cols-[minmax(380px,460px)_1fr]">
      <div className="relative z-10 flex flex-col justify-center bg-white px-8 py-12 shadow-[0_0_60px_-20px_rgb(33_38_84/0.35)] sm:px-12">
        <Wordmark />
        <h1 className="mb-1 mt-10 text-2xl font-bold text-navy">{title}</h1>
        <p className="mb-6 text-sm text-navy-700">نظام التشغيل الداخلي لفريق إيرلي أرايف</p>
        <div className="animate-rise">{children}</div>
        <p className="mt-10 text-xs text-mist">الرياض، الطريق الدائري الشرقي، حي الازدهار</p>
      </div>

      <div className="sky relative hidden overflow-hidden lg:block" aria-hidden>
        <div className="absolute inset-x-16 top-[24%]">
          <p className="text-[40px] font-bold leading-tight text-navy">
            شحنتك توصل
            <br />
            قبل موعدها
          </p>
          <RouteLine className="mt-6 max-w-lg" />
        </div>
        {/* Skyline stands in front of the Sadu band, as on the banner */}
        <div className="absolute inset-x-0 bottom-0 h-[46%] max-h-[440px]">
          <div className="sadu-band absolute inset-x-0 top-[43.7%] h-[15.9%]" />
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/brand/skyline.png" alt="" className="absolute bottom-0 left-0 h-full w-auto" />
        </div>
      </div>
    </div>
  );
}

export const inputCls =
  'w-full rounded-lg border border-sand-200 bg-white px-3 py-2.5 outline-none transition hover:border-mist focus:border-orange focus:ring-3 focus:ring-orange/15';
export const buttonCls =
  'w-full rounded-lg bg-navy px-4 py-2.5 font-medium text-sand shadow-[inset_0_-2px_0_rgb(0_0_0/0.25)] transition hover:bg-navy-700 active:scale-[0.98]';
