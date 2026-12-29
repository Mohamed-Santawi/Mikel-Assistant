export function AuthShell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="flex min-h-screen items-center justify-center bg-navy p-6">
      <div className="w-full max-w-sm rounded-2xl bg-white p-8 shadow-xl">
        <div className="mb-6 border-b-4 border-orange pb-4 text-center">
          <div className="text-2xl font-bold tracking-wide text-navy">EARLY ARRIVE</div>
          <div className="text-xs text-navy-700">إيرلي أرايف — نظام التشغيل</div>
        </div>
        <h1 className="mb-4 text-lg font-semibold text-navy">{title}</h1>
        {children}
      </div>
    </div>
  );
}

export const inputCls = 'w-full rounded-lg border border-mist/50 bg-white px-3 py-2 outline-none focus:border-orange';
export const buttonCls = 'w-full rounded-lg bg-navy px-4 py-2 font-medium text-sand hover:bg-navy-700';
