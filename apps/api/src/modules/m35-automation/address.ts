/** E.164 for WhatsApp numbers (Meta sends digits only), lower-case for email. */
export function normalizeAddress(channel: 'WHATSAPP' | 'EMAIL', a: string): string {
  if (channel === 'EMAIL') return (a.match(/<([^>]+)>/)?.[1] ?? a).trim().toLowerCase();
  const digits = a.replace(/[^\d]/g, '').replace(/^00/, '');
  return `+${digits}`;
}

