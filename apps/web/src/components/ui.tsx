import Link from 'next/link';
import { STATUS_AR } from '@/lib/labels';

export function PageTitle({
  title,
  sub,
  action,
}: {
  title: React.ReactNode;
  sub?: React.ReactNode;
  action?: React.ReactNode;
}) {
  return (
    <div className="mb-6 flex items-end justify-between gap-4">
      <div>
        <h1 className="text-2xl font-bold">{title}</h1>
        {sub && <p className="mt-1 text-sm text-navy-700">{sub}</p>}
      </div>
      {action}
    </div>
  );
}

export function Card({ children, className = '' }: { children: React.ReactNode; className?: string }) {
  return <div className={`rounded-xl border border-mist/30 bg-white p-5 shadow-sm ${className}`}>{children}</div>;
}

export function Stat({
  label,
  value,
  href,
  accent,
}: {
  label: string;
  value: React.ReactNode;
  href?: string;
  accent?: boolean;
}) {
  const body = (
    <Card className={accent ? 'border-orange/60' : ''}>
      <div className="text-sm text-navy-700">{label}</div>
      <div className={`mt-2 text-3xl font-bold ${accent ? 'text-orange' : ''}`}>{value}</div>
    </Card>
  );
  return href ? (
    <Link href={href} className="block transition hover:-translate-y-0.5">
      {body}
    </Link>
  ) : (
    body
  );
}

const TONE: Record<string, string> = {
  OPEN: 'bg-orange/15 text-orange',
  PENDING_APPROVAL: 'bg-orange/15 text-orange',
  RETURNED: 'bg-orange/15 text-orange',
  APPROVED: 'bg-emerald-100 text-emerald-700',
  REJECTED: 'bg-red-100 text-red-700',
  ESCALATED: 'bg-red-100 text-red-700',
  SUPERSEDED: 'bg-mist/20 text-navy-700',
  WAITING_STAFF: 'bg-orange/15 text-orange',
  REQUESTED: 'bg-orange/15 text-orange',
  HIGH: 'bg-red-100 text-red-700',
  CRITICAL: 'bg-red-100 text-red-700',
  FAILED: 'bg-red-100 text-red-700',
  CANCELLED: 'bg-mist/20 text-navy-700',
  DONE: 'bg-emerald-100 text-emerald-700',
  DELIVERED: 'bg-emerald-100 text-emerald-700',
  ANSWERED: 'bg-emerald-100 text-emerald-700',
  RESPONDED: 'bg-emerald-100 text-emerald-700',
  READ: 'bg-emerald-100 text-emerald-700',
  SENT: 'bg-sky-100 text-sky-700',
};
export function Badge({ v, label }: { v: string; label?: string }) {
  return (
    <span
      className={`inline-block rounded-full px-2.5 py-0.5 text-xs font-medium ${TONE[v] ?? 'bg-navy/10 text-navy'}`}
    >
      {label ?? STATUS_AR[v] ?? v}
    </span>
  );
}

export function Table({ head, children, empty }: { head: string[]; children: React.ReactNode; empty?: string }) {
  const rows = Array.isArray(children) ? children.length : children ? 1 : 0;
  return (
    <div className="overflow-x-auto rounded-xl border border-mist/30 bg-white">
      <table className="w-full text-sm">
        <thead className="bg-sand text-right text-navy-700">
          <tr>
            {head.map((h) => (
              <th key={h} className="px-4 py-3 font-medium">
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-mist/20">{children}</tbody>
      </table>
      {!rows && <p className="p-6 text-center text-sm text-navy-700">{empty ?? 'لا توجد بيانات'}</p>}
    </div>
  );
}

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
      <span className="mb-1 block text-navy-700">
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
          className="w-full rounded-lg border border-mist/50 bg-white px-3 py-2 outline-none focus:border-orange"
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
    <select
      name={name}
      defaultValue={defaultValue}
      className="w-full rounded-lg border border-mist/50 bg-white px-3 py-2 outline-none focus:border-orange"
    >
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
}: {
  children: React.ReactNode;
  tone?: 'primary' | 'ghost' | 'danger';
  name?: string;
  value?: string;
}) {
  const cls =
    tone === 'primary'
      ? 'bg-navy text-sand hover:bg-navy-700'
      : tone === 'danger'
        ? 'bg-red-600 text-white hover:bg-red-700'
        : 'border border-mist/60 bg-white hover:border-orange';
  return (
    <button name={name} value={value} className={`rounded-lg px-4 py-2 text-sm font-medium transition ${cls}`}>
      {children}
    </button>
  );
}

export function ErrorNote({ error }: { error?: string }) {
  return error ? <p className="mb-4 rounded-lg bg-red-50 p-3 text-sm text-red-700">{error}</p> : null;
}
