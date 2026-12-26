import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const component = readFileSync(new URL('./components/CentralAdminPanel.tsx', import.meta.url), 'utf8');
const styles = readFileSync(new URL('./components/CentralAdminPanel.css', import.meta.url), 'utf8');

describe('Central Administration accessibility contracts', () => {
  it('exposes an explicitly named modal dialog and a labelled opener', () => {
    expect(component).toContain('aria-haspopup="dialog"');
    expect(component).toContain('aria-expanded={open}');
    expect(component).toContain('role="dialog" aria-modal="true" aria-labelledby="central-admin-title"');
    expect(component).toContain('aria-label="Administration sections"');
    expect(component).toContain("aria-current={activeSection===item.id?'page':undefined}");
  });

  it('traps keyboard focus in the open dialog and supports Escape dismissal', () => {
    expect(component).toContain("document.addEventListener('keydown',onKeyDown)");
    expect(component).toContain("if(event.key==='Escape')");
    expect(component).toContain("event.shiftKey && document.activeElement===first");
    expect(component).toContain("!event.shiftKey && document.activeElement===last");
    expect(component).toContain('previous?.focus()');
  });

  it('provides accessible names for account and role creation/reset fields', () => {
    for (const label of ['New username','New user password','Role name','Role description']) {
      expect(component).toContain('aria-label="'+label+'"');
    }
    expect(component).toContain('aria-label={`Reset password for ${u.username}`}');
    expect(component).toContain('role="alert" aria-live="assertive"');
  });

  it('honours reduced motion and provides visible keyboard focus', () => {
    expect(component).toContain("prefers-reduced-motion: reduce");
    expect(styles).toContain(':focus-visible');
    expect(styles).toContain('@media (forced-colors:active)');
    expect(styles).toContain('@media (prefers-reduced-motion:reduce)');
  });
});
