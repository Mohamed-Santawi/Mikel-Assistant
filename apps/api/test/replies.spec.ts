import { describe, expect, it } from 'vitest';
import { R, saidSalam } from '../src/modules/m35-automation/replies';

describe('greeting replies', () => {
  it('answers salam with wa alaikum salam', () => {
    expect(saidSalam('السلام عليكم')).toBe(true);
    expect(R.menu('AR', 'أحمد', true).startsWith('وعليكم السلام')).toBe(true);
    expect(R.welcomeUnknown('AR', true).startsWith('وعليكم السلام')).toBe(true);
  });
  it('plain hello gets no salam line', () => {
    expect(saidSalam('هلا')).toBe(false);
    expect(R.welcomeUnknown('AR', false).startsWith('حيّاك الله')).toBe(true);
  });
  it('welcome for unknown senders opens no request number', () => {
    expect(R.welcomeUnknown('AR')).not.toMatch(/Q-\d/);
  });
});
