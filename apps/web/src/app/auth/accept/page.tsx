import { AuthShell } from '@/app/login/shell';
import { AcceptForm } from './form';

export const dynamic = 'force-dynamic';

/** Landing page of the invitation and password-reset e-mails (Supabase puts the tokens in the URL fragment). */
export default async function Accept({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  return (
    <AuthShell title="تعيين كلمة المرور">
      <AcceptForm error={error} />
    </AuthShell>
  );
}
