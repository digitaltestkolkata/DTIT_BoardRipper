import { useMemo, useState } from 'react';
import { IconExternalLink, IconSearch, IconShieldCheck } from '@tabler/icons-react';
import { useT } from '../i18n/react';
import {
  COMPONENT_SPEC_LABELS,
  EMPTY_COMPONENT_SPECS,
  compareComponentSpecs,
  componentSearchUrls,
  type ComponentSpecKey,
  type ComponentSpecs,
} from './component-equivalent';

const SPEC_KEYS = Object.keys(COMPONENT_SPEC_LABELS) as ComponentSpecKey[];

function SpecEditor({ title, value, onChange }: { title: string; value: ComponentSpecs; onChange: (next: ComponentSpecs) => void }) {
  return (
    <section className="ce-card">
      <h3>{title}</h3>
      {SPEC_KEYS.map(key => (
        <label className="ce-field" key={key}>
          <span>{COMPONENT_SPEC_LABELS[key]}</span>
          <input
            value={value[key]}
            onChange={event => onChange({ ...value, [key]: event.target.value })}
            placeholder={key === 'package' ? 'e.g. SO-8' : key === 'pinout' ? 'e.g. G-D-S / pin 1=Gate' : 'Enter value; use same units on both sides'}
            spellCheck={false}
          />
        </label>
      ))}
    </section>
  );
}

export function ComponentEquivalentPanel() {
  const t = useT();
  const [originalPart, setOriginalPart] = useState('');
  const [candidatePart, setCandidatePart] = useState('');
  const [manufacturer, setManufacturer] = useState('');
  const [original, setOriginal] = useState<ComponentSpecs>({ ...EMPTY_COMPONENT_SPECS });
  const [candidate, setCandidate] = useState<ComponentSpecs>({ ...EMPTY_COMPONENT_SPECS });
  const [originalSource, setOriginalSource] = useState('');
  const [candidateSource, setCandidateSource] = useState('');
  const [pinoutVerified, setPinoutVerified] = useState(false);
  const [packageVerified, setPackageVerified] = useState(false);
  const [compared, setCompared] = useState(false);

  const searchUrls = useMemo(() => componentSearchUrls(originalPart), [originalPart]);
  const result = useMemo(
    () => compareComponentSpecs(original, candidate, { pinoutVerified, packageVerified }),
    [original, candidate, pinoutVerified, packageVerified],
  );

  const resetComparison = () => setCompared(false);
  const openSource = (url: string) => window.open(url, '_blank', 'noopener,noreferrer');

  return (
    <div className="component-equivalent-panel" data-testid="component-equivalent-panel">
      <header className="ce-header">
        <div>
          <h2>{t('componentEquivalent.title', 'Component Equivalent Finder')}</h2>
          <p>{t('componentEquivalent.subtitle', 'Research alternative parts using manufacturer and distributor references, then compare datasheet specifications.')}</p>
        </div>
        <IconShieldCheck size={26} aria-hidden="true" />
      </header>

      <section className="ce-card">
        <h3>{t('componentEquivalent.search', 'Part number research')}</h3>
        <label className="ce-field">
          <span>{t('componentEquivalent.originalPart', 'Original component / MPN')}</span>
          <input value={originalPart} onChange={e => { setOriginalPart(e.target.value); resetComparison(); }} placeholder="e.g. AO4407A" spellCheck={false} />
        </label>
        <label className="ce-field">
          <span>{t('componentEquivalent.manufacturer', 'Manufacturer (optional)')}</span>
          <input value={manufacturer} onChange={e => setManufacturer(e.target.value)} placeholder="e.g. Alpha & Omega Semiconductor" />
        </label>
        <div className="ce-search-actions">
          {searchUrls.map(item => (
            <button type="button" className="ce-source-button" key={item.label} disabled={!originalPart.trim()} onClick={() => openSource(item.url)}>
              <IconSearch size={14} /> {item.label}
            </button>
          ))}
        </div>
        <p className="ce-note">External search pages open separately. Their results are research leads, not automatic verification. Prefer the manufacturer's official datasheet and record its exact revision below.</p>
      </section>

      <div className="ce-spec-grid">
        <SpecEditor title={t('componentEquivalent.originalSpecs', 'Original part specifications')} value={original} onChange={v => { setOriginal(v); resetComparison(); }} />
        <SpecEditor title={t('componentEquivalent.candidateSpecs', 'Alternative candidate specifications')} value={candidate} onChange={v => { setCandidate(v); resetComparison(); }} />
      </div>

      <section className="ce-card">
        <h3>{t('componentEquivalent.evidence', 'Datasheet evidence and technician checks')}</h3>
        <label className="ce-field">
          <span>Original datasheet URL</span>
          <input value={originalSource} onChange={e => { setOriginalSource(e.target.value); resetComparison(); }} placeholder="https://manufacturer.com/datasheet.pdf" />
        </label>
        <label className="ce-field">
          <span>Alternative datasheet URL</span>
          <input value={candidateSource} onChange={e => { setCandidateSource(e.target.value); resetComparison(); }} placeholder="https://manufacturer.com/datasheet.pdf" />
        </label>
        <label className="ce-check"><input type="checkbox" checked={pinoutVerified} onChange={e => { setPinoutVerified(e.target.checked); resetComparison(); }} /> I checked the pin functions and pin numbering against both datasheets.</label>
        <label className="ce-check"><input type="checkbox" checked={packageVerified} onChange={e => { setPackageVerified(e.target.checked); resetComparison(); }} /> I checked package, dimensions and PCB footprint compatibility.</label>
        <button type="button" className="ce-primary" onClick={() => setCompared(true)} disabled={!originalPart.trim() || !candidatePart.trim() || !/^https?:\/\//i.test(originalSource) || !/^https?:\/\//i.test(candidateSource)}>
          Compare recorded specifications
        </button>
        <label className="ce-field">
          <span>Alternative candidate MPN</span>
          <input value={candidatePart} onChange={e => { setCandidatePart(e.target.value); resetComparison(); }} placeholder="Enter candidate part number" spellCheck={false} />
        </label>
      </section>

      {compared && (
        <section className={`ce-result ce-result-${result.status}`} aria-live="polite" data-testid="component-equivalent-result">
          <h3>{result.status === 'not-equivalent' ? 'Not equivalent — mismatch detected' : result.status === 'potential-match' ? 'Potential match — not certified' : 'More evidence required'}</h3>
          <p><strong>{originalPart}</strong> compared with <strong>{candidatePart}</strong>{manufacturer ? ` · ${manufacturer}` : ''}</p>
          <ul>{result.reasons.map(reason => <li key={reason}>{reason}</li>)}</ul>
          {result.missing.length > 0 && <p>Missing fields: {result.missing.map(key => COMPONENT_SPEC_LABELS[key]).join(', ')}</p>}
          <p className="ce-note">This tool performs a conservative comparison of values entered by the user. It does not fetch, parse or authenticate PDF datasheets automatically, and it cannot certify a safe replacement. Validate the complete electrical limits, operating conditions, timing, thermal design and target-circuit behavior before fitting a candidate.</p>
        </section>
      )}

      <footer className="ce-footer">
        <IconExternalLink size={15} />
        Manufacturer and supplier references are opened as external web pages. Source availability, revision and authenticity must be checked by the technician.
      </footer>
    </div>
  );
}
