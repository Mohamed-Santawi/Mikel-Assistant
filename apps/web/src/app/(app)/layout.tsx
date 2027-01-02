import Link from 'next/link';
import { LogOut, Repeat2 } from 'lucide-react';
import { ROLE_AR } from '@/lib/labels';
import { Nav } from '@/components/nav';
import { Wordmark } from '@/components/brand';
import { AUTH_MODE } from '@/lib/auth-config';
import { DEMO_USERS, demoUser, hasRole, me } from '@/lib/api';
import { switchUser } from '@/app/actions';
import { signOut, switchCompany } from '@/app/auth-actions';

export const dynamic = 'force-dynamic';

const HIDDEN: string[] = [];

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const m = await me();
  return (
    <div className="min-h-screen md:flex">
      <aside className="relative bg-navy text-sand md:sticky md:top-0 md:flex md:h-screen md:w-64 md:shrink-0 md:flex-col">
        <div className="sadu-band h-4 md:h-5" aria-hidden />
        <div className="flex items-center justify-between px-5 pb-4 pt-5">
          <Wordmark tone="light" />
        </div>
        <div className="px-4 pb-3 md:flex-1 md:overflow-y-auto md:pb-6">
          <Nav admin={hasRole(m, 'ADM')} hidden={HIDDEN} />
        </div>
        <div className="hidden border-t border-white/10 px-5 py-4 text-[11px] leading-5 text-sand/45 md:block">
          الرياض والقاهرة
          <br />
          شحن جوي وبحري وبري وتخليص جمركي
        </div>
      </aside>
      <div className="min-w-0 flex-1">
        <header className="sticky top-0 z-20 flex flex-wrap items-center justify-end gap-3 border-b border-sand-200 bg-white/85 px-5 py-3 text-sm backdrop-blur md:px-8">
          {AUTH_MODE === 'demo' ? <DemoSwitcher /> : <UserBar m={m} />}
        </header>
        <main className="mx-auto max-w-6xl animate-rise p-5 md:p-8">{children}</main>
      </div>
    </div>
  );
}

/** First letter of the first name, on the brand navy with an orange edge. */
function Avatar({ name }: { name?: string | null }) {
  const letter = (name ?? '').trim().charAt(0) || '؟';
  return (
    <span
      aria-hidden
      className="grid size-9 shrink-0 place-items-center rounded-full bg-navy text-[15px] font-bold text-sand shadow-[inset_0_-3px_0_var(--color-orange)]"
    >
      {letter}
    </span>
  );
}

const chip = 'rounded-lg border border-sand-200 bg-white px-2.5 py-1.5 text-sm outline-none hover:border-mist';
const iconBtn =
  'inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-sm font-medium transition active:scale-95';

async function DemoSwitcher() {
  const u = await demoUser();
  return (
    <>
      <span className="ml-auto flex items-center gap-2 rounded-full bg-orange/12 px-3 py-1 text-xs font-medium text-orange-600">
        <span className="size-1.5 animate-pulse-dot rounded-full bg-orange" />
        وضع العرض التجريبي
      </span>
      <form action={switchUser} className="flex items-center gap-2">
        <select name="user" defaultValue={u.id} className={chip} aria-label="المستخدم">
          {DEMO_USERS.map((d) => (
            <option key={d.id} value={d.id}>
              {d.name}
            </option>
          ))}
        </select>
        <button className={`${iconBtn} bg-navy text-sand hover:bg-navy-700`}>
          <Repeat2 size={16} /> تبديل
        </button>
      </form>
      <Avatar name={u.name} />
    </>
  );
}

function UserBar({ m }: { m: Awaited<ReturnType<typeof me>> }) {
  return (
    <>
      {m.companies.length > 1 && (
        <form action={switchCompany} className="ml-auto flex items-center gap-2">
          <select name="company" defaultValue={m.company_id} className={chip} aria-label="الشركة">
            {m.companies.map((c) => (
              <option key={c.company_id} value={c.company_id}>
                {c.legal_name_ar}
              </option>
            ))}
          </select>
          <button className={`${iconBtn} border border-sand-200 hover:border-orange`}>
            <Repeat2 size={16} /> تبديل الشركة
          </button>
        </form>
      )}
      {m.companies.length === 1 && (
        <span className="ml-auto hidden text-navy-700 sm:inline">{m.companies[0]!.legal_name_ar}</span>
      )}
      <Link
        href="/account"
        title="حسابي"
        className="flex items-center gap-2.5 rounded-xl py-1 pe-1 ps-3 transition-colors hover:bg-sand"
      >
        <Avatar name={m.user?.display_name} />
        <span className="leading-tight">
          <span className="block font-semibold">{m.user?.display_name}</span>
          <span className="block text-[11px] text-navy-700">
            {m.roles.map((r) => ROLE_AR[r] ?? r).slice(0, 2).join('، ')}
          </span>
        </span>
      </Link>
      <form action={signOut}>
        <button
          className={`${iconBtn} text-navy-700 hover:bg-red-50 hover:text-red-700`}
          title="تسجيل الخروج"
          aria-label="تسجيل الخروج"
        >
          <LogOut size={16} />
          <span className="hidden sm:inline">خروج</span>
        </button>
      </form>
    </>
  );
}
