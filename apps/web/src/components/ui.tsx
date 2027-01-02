import Link from 'next/link';
import { Inbox, Mail, MessageCircle, type LucideIcon } from 'lucide-react';
import { STATUS_AR } from '@/lib/labels';

export function PageTitle({
  title,
  sub,
  action,
  icon: Icon,
  back,
}: {
  title: React.ReactNode;
  sub?: React.ReactNode;
  action?: React.ReactNode;
  icon?: LucideIcon;
  back?: { href: string; label: string };
}) {
  return (
    <div className="mb-7">
      {back && (
        <Link href={back.href} className="mb-3 inline-flex items-center gap-1 text-sm text-navy-700 hover:text-orange">
          <span aria-hidden>›</span> {back.label}
        </Link>
      )}
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex items-start gap-3.5">
          {Icon && (
            <span className="mt-0.5 grid size-11 shrink-0 place-items-center rounded-xl bg-navy text-sand shadow-[inset_0_-3px_0_var(--color-orange)]">
              <Icon size={21} strokeWidth={1.9} />
            </span>
          )}
          <div>
            <h1 className="text-[26px] font-bold leading-tight">{title}</h1>
            {sub && <p className="mt-1 max-w-[62ch] text-sm leading-6 text-navy-700">{sub}</p>}
          </div>
        </div>
        {action}
      </div>
    </div>
  );
}

export function Card({ children, className = '' }: { children: React.ReactNode; className?: string }) {
  return <div className={`rounded-xl border border-sand-200 bg-white p-5 ${className}`}>{children}</div>;
}

/** A card with a titled header row. */
export function Panel({
  title,
  icon: Icon,
  action,
  children,
  className = '',
}: {
  title: React.ReactNode;
  icon?: LucideIcon;
  action?: React.ReactNode;
  children: React.ReactNode;
  className?: string;
}) {
  return (
    <section className={`overflow-hidden rounded-xl border border-sand-200 bg-white ${className}`}>
      <header className="flex items-center justify-between gap-3 border-b border-sand-200 px-5 py-3.5">
        <h2 className="flex items-center gap-2 font-semibold">
          {Icon && <Icon size={18} className="text-orange" />}
          {title}
        </h2>
        {action}
      </header>
      <div className="p-5">{children}</div>
    </section>
  );
}

export function Stat({
  label,
  value,
  href,
  accent,
  icon: Icon,
}: {
  label: string;
  value: React.ReactNode;
  href?: string;
  accent?: boolean;
  icon?: LucideIcon;
}) {
  const body = (
    <div
      className={`group h-full rounded-xl border bg-white p-5 transition ${
        accent ? 'border-orange/50' : 'border-sand-200'
      } ${href ? 'hover:border-navy/40 hover:shadow-[0_6px_20px_-12px_rgb(33_38_84/0.45)]' : ''}`}
    >
      <div className="flex items-center justify-between text-sm text-navy-700">
        {label}
        {Icon && <Icon size={18} className={accent ? 'text-orange' : 'text-mist group-hover:text-navy'} />}
      </div>
      <div className={`mt-2 text-3xl font-bold ${accent ? 'text-orange' : ''}`}>{value}</div>
    </div>
  );
  return href ? (
    <Link href={href} className="block">
      {body}
    </Link>
  ) : (
    body
  );
}

const WARN = 'bg-orange/12 text-orange-600 [--dot:var(--color-orange)]';
const BAD = 'bg-red-50 text-red-700 [--dot:#dc2626]';
const GOOD = 'bg-emerald-50 text-emerald-700 [--dot:#059669]';
const INFO = 'bg-sky-50 text-sky-700 [--dot:#0284c7]';
const OFF = 'bg-sand text-navy-700 [--dot:var(--color-mist)]';
const TONE: Record<string, string> = {
  OPEN: WARN,
  WAITING_STAFF: WARN,
  REQUESTED: WARN,
  PENDING_APPROVAL: WARN,
  RETURNED: WARN,
  HIGH: BAD,
  CRITICAL: BAD,
  FAILED: BAD,
  REJECTED: BAD,
  ESCALATED: BAD,
  CANCELLED: OFF,
  SUPERSEDED: OFF,
  CLOSED: OFF,
  DONE: GOOD,
  DELIVERED: GOOD,
  ANSWERED: GOOD,
  RESPONDED: GOOD,
  READ: GOOD,
  APPROVED: GOOD,
  SENT: INFO,
};
export function Badge({ v, label }: { v: string; label?: string }) {
  return (
    <span
      className={`inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-medium ${
        TONE[v] ?? 'bg-navy/8 text-navy [--dot:var(--color-navy)]'
      }`}
    >
      <span className="size-1.5 rounded-full bg-[var(--dot)]" />
      {label ?? STATUS_AR[v] ?? v}
    </span>
  );
}

export function Empty({ text, icon: Icon = Inbox }: { text: string; icon?: LucideIcon }) {
  return (
    <div className="flex flex-col items-center gap-2 px-6 py-10 text-center text-sm text-navy-700">
      <span className="grid size-12 place-items-center rounded-full bg-sand text-mist">
        <Icon size={22} />
      </span>
      {text}
    </div>
  );
}

export function Table({ head, children, empty }: { head: string[]; children: React.ReactNode; empty?: string }) {
  const rows = Array.isArray(children) ? children.length : children ? 1 : 0;
  return (
    <div className="overflow-x-auto rounded-xl border border-sand-200 bg-white">
      <table className="w-full text-sm [&_tbody_tr]:transition-colors [&_tbody_tr:hover]:bg-sand/70 [&_td]:align-middle">
        <thead className="border-b border-sand-200 bg-sand/60 text-right text-[13px] text-navy-700">
          <tr>
            {head.map((h) => (
              <th key={h} className="whitespace-nowrap px-4 py-3 font-medium">
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-sand-200">{children}</tbody>
      </table>
      {!rows && <Empty text={empty ?? 'لا توجد بيانات'} />}
    </div>
  );
}

const inputCls =
  'w-full rounded-lg border border-sand-200 bg-white px-3 py-2 outline-none transition placeholder:text-mist hover:border-mist focus:border-orange focus:ring-3 focus:ring-orange/15';

export function Field({
  label,
  name,
  type = 'text',
  required,
  placeholder,
  defaultValue,
  dir,
  children,
}: {
  label: string;
  name: string;
  type?: string;
  required?: boolean;
  placeholder?: string;
  defaultValue?: string;
  dir?: 'ltr' | 'rtl';
  children?: React.ReactNode;
}) {
  return (
    <label className="block text-sm">
      <span className="mb-1.5 block font-medium text-navy-700">
        {label}
        {required && <span className="text-orange"> *</span>}
      </span>
      {children ?? (
        <input
          name={name}
          type={type}
          required={required}
          placeholder={placeholder}
          defaultValue={defaultValue}
          dir={dir}
          step={type === 'number' ? 'any' : undefined}
          className={inputCls}
        />
      )}
    </label>
  );
}

export function Select({
  name,
  options,
  defaultValue,
}: {
  name: string;
  options: [string, string][];
  defaultValue?: string;
}) {
  return (
    <select name={name} defaultValue={defaultValue} className={inputCls}>
      {options.map(([v, l]) => (
        <option key={v} value={v}>
          {l}
        </option>
      ))}
    </select>
  );
}

export function Button({
  children,
  tone = 'primary',
  name,
  value,
  icon: Icon,
}: {
  children: React.ReactNode;
  tone?: 'primary' | 'ghost' | 'danger' | 'accent';
  name?: string;
  value?: string;
  icon?: LucideIcon;
}) {
  const cls =
    tone === 'primary'
      ? 'bg-navy text-sand hover:bg-navy-700 shadow-[inset_0_-2px_0_rgb(0_0_0/0.25)]'
      : tone === 'accent'
        ? 'bg-orange text-white hover:bg-orange-600 shadow-[inset_0_-2px_0_rgb(0_0_0/0.18)]'
        : tone === 'danger'
          ? 'bg-red-600 text-white hover:bg-red-700'
          : 'border border-sand-200 bg-white hover:border-orange hover:text-orange-600';
  return (
    <button
      name={name}
      value={value}
      className={`inline-flex items-center justify-center gap-2 rounded-lg px-4 py-2 text-sm font-medium transition active:scale-[0.97] ${cls}`}
    >
      {Icon && <Icon size={16} />}
      {children}
    </button>
  );
}

export function ErrorNote({ error }: { error?: string }) {
  return error ? (
    <p role="alert" className="mb-4 rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">
      {error}
    </p>
  ) : null;
}

/** Segmented filter links (server-rendered, the current one is marked). */
export function Tabs({ items, current }: { items: { href: string; label: string; on: boolean }[]; current?: string }) {
  return (
    <div className="mb-5 inline-flex flex-wrap gap-1 rounded-xl border border-sand-200 bg-white p-1 text-sm" data-current={current}>
      {items.map((t) => (
        <Link
          key={t.href}
          href={t.href}
          aria-current={t.on ? 'page' : undefined}
          className={`rounded-lg px-3.5 py-1.5 transition-colors ${
            t.on ? 'bg-navy font-medium text-sand shadow-[inset_0_-2px_0_var(--color-orange)]' : 'text-navy-700 hover:bg-sand'
          }`}
        >
          {t.label}
        </Link>
      ))}
    </div>
  );
}

export function Channel({ c, text }: { c: string; text?: React.ReactNode }) {
  const wa = c === 'WHATSAPP';
  return (
    <span className="inline-flex items-center gap-1.5 whitespace-nowrap">
      <span
        className={`grid size-6 place-items-center rounded-full ${wa ? 'bg-emerald-50 text-emerald-600' : 'bg-sky-50 text-sky-600'}`}
      >
        {wa ? <MessageCircle size={13} /> : <Mail size={13} />}
      </span>
      {text ?? (wa ? 'واتساب' : 'إيميل')}
    </span>
  );
}
