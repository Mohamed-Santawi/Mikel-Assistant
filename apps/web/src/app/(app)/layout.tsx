import { Nav } from '@/components/nav';
import { AUTH_MODE } from '@/lib/auth-config';
import { DEMO_USERS, demoUser, hasRole, me } from '@/lib/api';
import { switchUser } from '@/app/actions';
import { signOut, switchCompany } from '@/app/auth-actions';

export const dynamic = 'force-dynamic';

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const m = await me();
  return (
    <div className="flex min-h-screen">
      <aside className="w-60 shrink-0 bg-navy p-4 text-sand">
        <div className="mb-8 border-b-4 border-orange pb-4">
          <div className="text-xl font-bold tracking-wide">EARLY ARRIVE</div>
          <div className="text-xs text-sand/70">إيرلي أرايف — نظام التشغيل</div>
        </div>
        <Nav admin={hasRole(m, 'ADM')} />
      </aside>
      <div className="flex-1">
        <header className="flex items-center justify-end gap-3 border-b border-mist/30 bg-white px-8 py-3 text-sm">
          {AUTH_MODE === 'demo' ? <DemoSwitcher /> : <UserBar m={m} />}
        </header>
        <main className="mx-auto max-w-6xl p-8">{children}</main>
      </div>
    </div>
  );
}

async function DemoSwitcher() {
  const u = await demoUser();
  return (
    <>
      <span className="rounded bg-orange/15 px-2 py-0.5 text-xs text-orange">وضع العرض التجريبي</span>
      <form action={switchUser} className="flex items-center gap-2">
        <span className="text-navy-700">المستخدم:</span>
        <select name="user" defaultValue={u.id} className="rounded border border-mist/50 px-2 py-1">
          {DEMO_USERS.map((d) => (
            <option key={d.id} value={d.id}>
              {d.name}
            </option>
          ))}
        </select>
        <button className="rounded bg-navy px-3 py-1 text-sand">تبديل</button>
      </form>
    </>
  );
}

function UserBar({ m }: { m: Awaited<ReturnType<typeof me>> }) {
  return (
    <>
      {m.companies.length > 1 && (
        <form action={switchCompany} className="flex items-center gap-2">
          <select name="company" defaultValue={m.company_id} className="rounded border border-mist/50 px-2 py-1">
            {m.companies.map((c) => (
              <option key={c.company_id} value={c.company_id}>
                {c.legal_name_ar}
              </option>
            ))}
          </select>
          <button className="rounded border border-mist/60 px-3 py-1">تبديل الشركة</button>
        </form>
      )}
      {m.companies.length === 1 && <span className="text-navy-700">{m.companies[0]!.legal_name_ar}</span>}
      <span className="font-medium">{m.user?.display_name}</span>
      <span className="text-xs text-navy-700" dir="ltr">
        {m.roles.join(' · ')}
      </span>
      <form action={signOut}>
        <button className="rounded bg-navy px-3 py-1 text-sand">خروج</button>
      </form>
    </>
  );
}
