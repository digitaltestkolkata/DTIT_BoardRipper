import { describe, expect, it } from 'vitest';
import { compareComponentSpecs, EMPTY_COMPONENT_SPECS, componentSearchUrls } from './component-equivalent';

describe('component equivalent comparison', () => {
  it('does not certify incomplete data', () => {
    const result = compareComponentSpecs(EMPTY_COMPONENT_SPECS, EMPTY_COMPONENT_SPECS, { pinoutVerified: false, packageVerified: false });
    expect(result.status).toBe('needs-review');
    expect(result.missing.length).toBeGreaterThan(0);
  });

  it('rejects a candidate with a lower voltage rating', () => {
    const original = { ...EMPTY_COMPONENT_SPECS, maxVoltage: '30' };
    const candidate = { ...EMPTY_COMPONENT_SPECS, maxVoltage: '20' };
    expect(compareComponentSpecs(original, candidate, { pinoutVerified: true, packageVerified: true }).status).toBe('not-equivalent');
  });

  it('rejects a mismatched package', () => {
    const original = { ...EMPTY_COMPONENT_SPECS, package: 'SO-8' };
    const candidate = { ...EMPTY_COMPONENT_SPECS, package: 'SOT-23' };
    expect(compareComponentSpecs(original, candidate, { pinoutVerified: true, packageVerified: true }).status).toBe('not-equivalent');
  });

  it('returns only a potential match when all recorded values and technician checks are present', () => {
    const specs = { ...EMPTY_COMPONENT_SPECS };
    for (const key of Object.keys(specs) as (keyof typeof specs)[]) specs[key] = '1';
    const result = compareComponentSpecs(specs, specs, { pinoutVerified: true, packageVerified: true });
    expect(result.status).toBe('potential-match');
    expect(result.reasons.join(' ')).toContain('Confirm all datasheet conditions');
  });

  it('creates search links only when a part number is provided', () => {
    expect(componentSearchUrls('')).toHaveLength(0);
    expect(componentSearchUrls('AO4407A').some(item => item.label === 'TI Cross-Reference')).toBe(true);
  });
});
