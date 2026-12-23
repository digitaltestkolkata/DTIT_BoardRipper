export type ComponentSpecKey =
  | 'package'
  | 'pinout'
  | 'maxVoltage'
  | 'maxCurrent'
  | 'power'
  | 'rdsOn'
  | 'gateVoltage'
  | 'frequency'
  | 'thermalResistance';

export type ComponentSpecs = Record<ComponentSpecKey, string>;

export const COMPONENT_SPEC_LABELS: Record<ComponentSpecKey, string> = {
  package: 'Package / footprint',
  pinout: 'Pinout / pin functions',
  maxVoltage: 'Maximum voltage',
  maxCurrent: 'Maximum current',
  power: 'Power dissipation',
  rdsOn: 'RDS(on)',
  gateVoltage: 'Gate / control voltage',
  frequency: 'Switching / operating frequency',
  thermalResistance: 'Thermal resistance',
};

export const EMPTY_COMPONENT_SPECS: ComponentSpecs = {
  package: '',
  pinout: '',
  maxVoltage: '',
  maxCurrent: '',
  power: '',
  rdsOn: '',
  gateVoltage: '',
  frequency: '',
  thermalResistance: '',
};

export type CompatibilityStatus = 'not-equivalent' | 'needs-review' | 'potential-match';

export interface CompatibilityResult {
  status: CompatibilityStatus;
  reasons: string[];
  missing: ComponentSpecKey[];
}

/**
 * Conservative comparison only. Values are not unit-converted; numeric ratings
 * must be entered using the same units. A candidate is never auto-certified as
 * a drop-in replacement by this function.
 */
export function compareComponentSpecs(
  original: ComponentSpecs,
  candidate: ComponentSpecs,
  confirmations: { pinoutVerified: boolean; packageVerified: boolean },
): CompatibilityResult {
  const reasons: string[] = [];
  const uncomparable: string[] = [];
  const missing = (Object.keys(COMPONENT_SPEC_LABELS) as ComponentSpecKey[])
    .filter(key => !original[key].trim() || !candidate[key].trim());

  const normalize = (value: string) => value.trim().toLowerCase().replace(/\s+/g, '');
  if (original.package && candidate.package && normalize(original.package) !== normalize(candidate.package)) {
    reasons.push('Package / footprint differs.');
  }
  if (original.pinout && candidate.pinout && normalize(original.pinout) !== normalize(candidate.pinout)) {
    reasons.push('Pinout description differs.');
  }
  if (original.maxVoltage && candidate.maxVoltage) {
    const a = Number(original.maxVoltage);
    const b = Number(candidate.maxVoltage);
    if (!Number.isFinite(a) || !Number.isFinite(b)) uncomparable.push('Maximum voltage must be entered as numeric values in the same unit.');
    else if (b < a) reasons.push('Candidate maximum voltage is lower.');
  }
  if (original.maxCurrent && candidate.maxCurrent) {
    const a = Number(original.maxCurrent);
    const b = Number(candidate.maxCurrent);
    if (!Number.isFinite(a) || !Number.isFinite(b)) uncomparable.push('Maximum current must be entered as numeric values in the same unit.');
    else if (b < a) reasons.push('Candidate maximum current is lower.');
  }
  if (original.power && candidate.power) {
    const a = Number(original.power);
    const b = Number(candidate.power);
    if (!Number.isFinite(a) || !Number.isFinite(b)) uncomparable.push('Power dissipation must be entered as numeric values in the same unit.');
    else if (b < a) reasons.push('Candidate power dissipation rating is lower.');
  }
  if (original.rdsOn && candidate.rdsOn) {
    const a = Number(original.rdsOn);
    const b = Number(candidate.rdsOn);
    if (!Number.isFinite(a) || !Number.isFinite(b)) uncomparable.push('RDS(on) must be entered as numeric values in the same unit.');
    else if (b > a) reasons.push('Candidate RDS(on) is higher.');
  }
  for (const key of ['gateVoltage', 'frequency'] as const) {
    if (original[key] && candidate[key] && normalize(original[key]) !== normalize(candidate[key])) {
      uncomparable.push(`${COMPONENT_SPEC_LABELS[key]} differs; circuit-specific operating range review is required.`);
    }
  }
  if (original.thermalResistance && candidate.thermalResistance) {
    const a = Number(original.thermalResistance);
    const b = Number(candidate.thermalResistance);
    if (!Number.isFinite(a) || !Number.isFinite(b)) uncomparable.push('Thermal resistance must be numeric and use the same unit.');
    else if (b > a) reasons.push('Candidate thermal resistance is higher.');
  }

  if (reasons.length) return { status: 'not-equivalent', reasons, missing };
  if (missing.length || uncomparable.length || !confirmations.pinoutVerified || !confirmations.packageVerified) {
    return {
      status: 'needs-review',
      reasons: [
        'All required specifications and datasheet evidence must be checked by a technician.',
        ...uncomparable,
        ...(!confirmations.pinoutVerified ? ['Pin-to-pin compatibility has not been confirmed.'] : []),
        ...(!confirmations.packageVerified ? ['Physical package / footprint has not been confirmed.'] : []),
      ],
      missing,
    };
  }
  return {
    status: 'potential-match',
    reasons: ['Entered values show no detected rating mismatch. Confirm all datasheet conditions and validate in the target circuit before installation.'],
    missing,
  };
}

export function componentSearchUrls(partNumber: string): Array<{ label: string; url: string }> {
  const q = partNumber.trim();
  if (!q) return [];
  const exact = encodeURIComponent('"'+q+'"');
  return [
    { label: 'TI Cross-Reference', url: 'https://www.ti.com/cross-reference-search/en-us' },
    { label: 'DigiKey Cross Reference', url: 'https://www.digikey.com/en/help-support/products/cross-reference-tool' },
    { label: 'LCSC Cross Reference', url: 'https://www.lcsc.com/tools/cross-reference' },
    { label: 'onsemi Cross Reference', url: 'https://www.onsemi.com/products/product-services/cross-references' },
    { label: 'Mouser Search Tools', url: 'https://www.mouser.com/en/searchtools/' },
    { label: 'Search exact MPN + datasheet', url: `https://www.google.com/search?q=${exact}+datasheet` },
  ];
}
