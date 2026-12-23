# Component Equivalent Finder

## Scope in this release

The Component Finder is a new sidebar destination in the DTIT BoardView application. It provides a source-guided workflow for researching substitute components and recording a conservative, technician-reviewed comparison.

## Supported workflow

1. Enter the original manufacturer part number (MPN).
2. Open one or more manufacturer / distributor cross-reference tools.
3. Identify a candidate MPN and review both official datasheets, including revision and package details.
4. Enter the original and candidate specifications using the same units.
5. Record the two datasheet URLs and explicitly confirm pinout and package checks.
6. Run the local comparison. The result can be:
   - **Not equivalent** — a mismatch was detected in a field with a conservative comparison rule.
   - **More evidence required** — data is missing, a numeric field is not parseable, or a technician confirmation is absent.
   - **Potential match — not certified** — no implemented mismatch was detected in the entered fields. This is not a drop-in replacement approval.

## Search sources

- Texas Instruments Cross-Reference: https://www.ti.com/cross-reference-search/en-us
- DigiKey Cross Reference Tool: https://www.digikey.com/en/help-support/products/cross-reference-tool
- LCSC Cross Reference Tool: https://www.lcsc.com/tools/cross-reference
- onsemi Cross Reference: https://www.onsemi.com/products/product-services/cross-references
- Mouser Search Tools: https://www.mouser.com/en/searchtools/
- Exact MPN + datasheet web search is provided as a fallback.

These tools can generate candidate suggestions. Their own disclosures recommend reviewing datasheets and application-specific requirements; therefore this application does not ingest their results or promote them to verified status automatically.

## Comparison rules and limitations

- Package and pinout text must match exactly after whitespace/case normalization.
- Maximum voltage, maximum current and power dissipation must be numeric and entered in the same units; the candidate must not be lower.
- RDS(on) and thermal resistance must be numeric and entered in the same units; the candidate must not be higher.
- Gate/control voltage and switching frequency differences require manual circuit-specific review.
- Every displayed specification field must be populated before a potential match can be shown.
- Pinout and package confirmations are explicit technician checkboxes.
- Datasheet URLs are required as evidence references, but the application does not download, parse, authenticate or compare PDF contents in this version.
- No supplier API credentials are required. No claim is made that external search results are complete, current, or manufacturer-authenticated.

**Never install a candidate based only on this panel.** Review full absolute maximum ratings, recommended operating conditions, transfer/switching characteristics, timing, thermal design, transient behavior, package drawing, pin numbering and the target circuit. Obtain qualified engineering review for safety-critical or high-energy designs.

## Next engineering stages

1. Add a provider adapter with documented API access and rate limits, where an official/free API exists.
2. Retrieve datasheet metadata and revision hashes, then parse PDFs with page-level provenance.
3. Add device-family templates (MOSFET, regulator, charger IC, diode, BJT, logic IC, passives).
4. Add unit-aware numeric comparisons and family-specific hard constraints.
5. Add persistent comparison history and PDF export.
6. Add integration tests using known manufacturer datasheet pairs; do not use AI-only judgments as pass criteria.
