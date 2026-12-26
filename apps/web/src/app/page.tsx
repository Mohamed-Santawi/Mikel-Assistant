import { MODULES } from '@/lib/modules';
import { t } from '@/lib/i18n';

export default function Home() {
  const l = t.ar;
  return (
    <main className="mx-auto max-w-6xl p-8">
      <header className="mb-10 flex items-center justify-between border-b-4 border-orange pb-4">
        <h1 className="text-3xl font-bold tracking-tight">{l.appName}</h1>
        <span className="rounded bg-navy px-3 py-1 text-sm text-sand">{l.dashboard}</span>
      </header>
      <h2 className="mb-4 text-lg font-semibold">{l.modules}</h2>
      <ul className="grid grid-cols-2 gap-4 md:grid-cols-4">
        {MODULES.map((m) => (
          <li key={m.code} className="rounded-lg border border-mist/40 bg-white p-4 shadow-sm">
            <div className="text-xs font-bold text-orange">{m.code}</div>
            <div className="mt-1 font-semibold">{m.ar}</div>
            <div className="text-xs text-navy-700" dir="ltr">{m.en}</div>
          </li>
        ))}
      </ul>
    </main>
  );
}
