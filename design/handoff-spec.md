# VEAYOS Allopathy ClinicalOS — Figma design handoff spec

Dec 29, 2026 · @Aastha

## Status

The token foundations and the component library are built in Figma; the consultation workspace screen is specified here but not yet drawn, because the Figma MCP tool-call limit on the Starter plan was reached mid-build.

File: [VEAYOS Allopathy ClinicalOS — Product Design System](https://www.figma.com/design/aJb7ZSVESgZOU5Iz15fUPW)

| Area | State | Detail |
| --- | --- | --- |
| Colour primitives | Built | 44 variables, sampled from the Allopathy brochure |
| Semantic colour | Built | 48 aliased tokens, scoped, with web code syntax |
| Spacing, radius, size, stroke | Built | 31 variables on a 4px grid |
| Type scale | Built | 18 size and line-height variables, 15 text styles |
| Effect styles | Built | 3 elevations plus a focus ring |
| Button, Field, Chip | Built | 20, 5 and 7 variants |
| Patient header | Built | 4 variants, masked and allergy |
| Token card | Built | 4 queue states |
| Connection bar | Built | Online, syncing, offline |
| Alert banner | Built | 4 severities |
| AI reference card | Built | 5 types matching the brochure’s Medicine AI features |
| Consultation workspace | Specified, not drawn | Full build spec is in this doc |
| Remaining spine screens | Not started | Inventory is in this doc |

Everything built is bound to variables rather than hard-coded, so adding modes later re-themes the whole file without redrawing anything.

## Figma plan constraints

The Figma team is on Starter, and four of its limits bite directly on a dev-handoff system for a four-specialty product. This is a tooling decision to make before the next build pass, not a design question.

| Limit on Starter | What it blocks | Workaround used | Cost of the workaround |
| --- | --- | --- | --- |
| 3 pages per file | The 12-page structure (foundations, components, one page per flow) | Sections inside 3 pages | Navigation gets worse as screens are added; no per-flow permalinks |
| 1 mode per variable collection | Light/Dark, and Comfortable/Compact density | Single Light + Comfortable set | Dark mode and the density switch cannot be designed or handed off |
| No publishable libraries | Allopathy, Ayurveda, Dental and Homeopathy sharing one system | None available | Each specialty needs a manual copy; they will drift within weeks |
| MCP tool-call cap | Agent-assisted building past roughly a dozen write calls | None available | Build pauses until the cap resets |

The library limit is the expensive one. The website sells one ClinicalOS with four specialty editions, so the four products must look like one product. Without a shared library that is a copy-paste discipline nobody sustains.

Density is the second. An OPD doctor seeing 40 patients a day and a front-desk machine running at 1366px need the compact row height; a Compact mode is one variable mode on Professional and a full redraw without it.

Everything built so far is bound to variables, so switching to Professional means adding modes and publishing — not rebuilding.

## The five binding decisions

These five rules are encoded in the components themselves, so a designer who uses the library gets them by default and has to work to break them. Each one exists because VEAYOS makes a promise in its brochure or on its site that the UI has to keep.

### 1. Offline is a UI state, not a toast

Offline-first is the headline differentiator. A toast that disappears is not enough: staff need to know, at any moment, what still works.

The rule: a persistent Connection bar sits under the top bar on every screen, in one of three states. The offline state names the capabilities that are paused — Medicine AI, WhatsApp and SMS, telehealth, ABHA sync — and the count of queued records. Every screen in the clinical spine ships an Offline variant in the flow pages, not just the happy path. Features that need the network are visibly disabled with the reason shown, never silently missing.

### 2. The AI rail must look subordinate to the record

The brochure says “never an autonomous diagnosis or prescription” and the site says the practitioner validates every observation. That has to be visible, not just true.

The rule, built into the AI reference card: an off-brand violet so model output never reads as clinic data; a 3px left rule marking the boundary; an “AI reference” chip always present; nothing ever auto-written into the prescription — “Insert into Rx” is an explicit action; the disclaimer is part of the component, not an optional caption. Insert and dismiss are both audit-stamped against the signing clinician. Interaction, renal and pregnancy types borrow the semantic colour for the title only; the container stays AI-coloured.

### 3. The 15-second prescription is a measurable claim

The site sells 15-second multilingual e-prescriptions. That is a design constraint with a stopwatch attached.

The rule: the path from opening the Rx composer to a signed prescription is keyboard-first and voice-first, with no modal dialogs in it. Dose, route, frequency, duration and quantity are all reachable without the mouse. Prototype the path and time it with a real medicine name before the screen is signed off. The commit bar carries the target so it stays visible to whoever is designing.

### 4. DPDP masking is a role-driven view mode, not a settings page

Masking has to be a property of components, or it gets applied unevenly and leaks.

The rule, built into the Patient header: identity is masked — name to initials, partial UHID, partial phone, partial ABHA. Clinical values are not masked, because withholding them from a nurse is a safety risk. The masked chip always names the role causing the mask, so staff never think data is missing or broken. Reports and exports inherit the same variant.

### 5. Print is a design surface, not an afterthought

What the patient physically carries out of the clinic is the letterhead prescription and the GST invoice.

The rule: A4 and A5 artboards for the prescription in English, Hindi and Marathi, and for the invoice, designed to the same token set as the screens. Devanagari uses Noto Sans Devanagari — Roboto has no Devanagari coverage, so a Latin-only stack silently falls back and the Hindi prescription ships in the wrong typeface. Private clinical notes must be provably absent from the printed sheet, which the brochure promises explicitly.

## Brand to product translation

The brochure and the product UI share one brand but need two different languages: the brochure is marketing, the OPD screen is a tool a doctor uses 40 times a day. Same tokens, different density, and a set of additions the marketing brand simply does not define.

### Colour sampled from the brochure

These were eyedropped from the brochure PDF rather than taken from the website, so the product matches the material the company actually sends to doctors.

| Token | Hex | Source in the brochure |
| --- | --- | --- |
| navy/900 | #011C43 | VEAYOS wordmark |
| navy/800 | #04215A | Headline ink |
| blue/900 | #034291 | Logo mark, deep blue |
| blue/700 | #0D59B5 | Section labels and numbered badges |
| blue/600 | #0E64AE | Footer bar |
| teal/600 | #119E95 | Logo mark, teal |
| teal/500 | #129E8A | The word “workflow.” |
| teal/800 | #0A556E | Deep teal wave |
| blue/50 | #EEF5FB | Page tint |

One substitution: text/accent aliases teal/700 (#0D8A82, the website’s darker teal) rather than the brochure’s #119E95, which does not clear AA on white at body size.

### What had to be added

The marketing brand has no vocabulary for the things a clinical UI spends most of its time saying. These are new and should be treated as part of the brand from now on.

- **Status colours.** Critical red, warning amber, success green — chosen to sit beside navy and teal without the red reading as a brand colour.
- **Connectivity and masking.** Offline slate, sync blue, masked slate, each with a paired foreground.
- **Queue lifecycle.** One hue per OPD token state: waiting, in consultation, done, no-show.
- **An off-brand AI violet.** Deliberately outside the palette so model output can never be mistaken for clinic record data.

### Type

Poppins for headings and Roboto for body carry over from the site, but the scale does not: the site runs 50px headlines and 19px body, which is unusable in a dense screen. The product ramp is 11/12/13/14/16/20/24/32 with 14px as the UI default.

Two additions. Roboto Mono carries anything a clinician reads as a number — vitals, doses, amounts, token numbers — so digits align in a column. Noto Sans Devanagari carries Hindi and Marathi, which the Latin stack cannot render at all.

### Density and shape

The 10px brand radius from the website cards is kept as radius/lg. Pill radius is confined to primary CTAs and status chips; using it on dense toolbar controls, as the marketing site does on its buttons, wastes horizontal space and makes a toolbar look like a row of marketing buttons.

Mascots belong in empty states, onboarding, login, offline screens and the Patient Care App — never in the consultation chrome. The brochure cover already assigns one mascot per module (thermometer to OPD queue, stethoscope to consultation, clipboard to Rx, first-aid kit to records and ops, doctor-bot to the AI), which gives module empty states a consistent illustration set for free.

## Component inventory

Eight component sets are built and bound to variables. Each carries a written description in Figma explaining its rules, so the reasoning travels with the component rather than living only in this doc.

| Component | Variants | Rules it enforces |
| --- | --- | --- |
| Button | Variant x Size x State, 20 | Accent teal reserved for clinical commit actions (Sign and print, Complete consultation) so it keeps its meaning. Hover is a token, not a variant. No pill radius in dense screens. |
| Field | State, 5 | Numeric values in Roboto Mono so vitals align. Focus is a 2px border plus the focus-ring effect, because the Rx path is keyboard-first. Readonly marks synced ABHA data the clinic cannot edit. |
| Chip | Tone, 7 | Tone=AI only ever marks model output. Tone=Critical is allergies and contraindications only. |
| Patient header | Masked x Allergy, 4 | Decision 4. Identity masks, clinical values do not. The chip names the role causing the mask. |
| Token card | Status, 4 | Shared by the front-desk board and the doctor’s list. Mono token numbers so a queue scans as a column. |
| Connection bar | State, 3 | Decision 1. Names the paused capabilities and the queued record count. |
| Alert banner | Severity, 4 | Critical carries a 3px left rule so it survives greyscale and poor clinic monitors. Critical never auto-dismisses. |
| AI reference card | Type, 5 | Decision 2. Types map 1:1 to the brochure’s Medicine AI features. Explicit Insert, built-in disclaimer. |

### Still to build

In rough dependency order. The first four are needed by the consultation workspace.

| Component | Variants needed | Notes |
| --- | --- | --- |
| Tab bar | Active, default, with count badge | Consultation sections, patient record sections |
| Section card | Default, collapsed, empty, offline-disabled | The container every consultation section sits in |
| Vitals row | Default, out-of-range, not recorded | Out-of-range needs a non-alarming treatment — a flag, not a red field |
| Medicine line item | Default, editing, flagged, inserted-from-AI | Inserted-from-AI must stay visually traceable after insertion |
| Table | Header, row, selected, dense | Row height bound to size/row-default |
| Nav item | Active, default, with badge | Built inline on the screen; needs extracting into a component |
| Search and command palette | Default, results, empty, offline | Carries the keyboard-first promise |
| Modal and sheet | Small, medium, destructive-confirm | Must not appear in the 15-second Rx path |
| Toast | Info, success, error | For transient confirmations only — never for connectivity |
| Empty state | One per module | Where the brochure mascots live |
| Icon set | \~40 at 20px, 1.5px stroke | Eight drawn inline on the nav rail so far; needs a proper set |
| Print blocks | Letterhead, Rx body, signature and seal, GST invoice | Decision 5. A4 and A5, three languages |

## Consultation workspace — build spec

Build this screen before any other, because it is the hardest layout and every other screen inherits its rules. Design at 1440x980 and check at 1366 before sign-off, since clinic desktops are old.

### Region widths at 1440

| Region | Width | Token | Notes |
| --- | --- | --- | --- |
| Nav rail | 72 | size/nav | Icon plus 9px label, surface/brand |
| Body padding | 16 each side | space/4 |  |
| Patient context rail | 280 | size/rail-patient | Left |
| Consultation column | 704 | fill | Centre |
| Medicine AI rail | 320 | size/rail-ai | Right |
| Gaps between columns | 16 | space/4 |  |

Vertically: top bar 56 (size/topbar), connection bar 40, patient header 72, body fills, commit bar 64.

At 1366 the AI rail collapses to a 48px edge tab that expands over the consultation column. It does not shrink — a narrow AI rail invites cramming, and the rail is the one thing that must never compete with the record.

### Centre column — the consultation form

Four sections, taken directly from brochure page 4, each a Section card with a tab anchor above:

1. **Complaints** — onset, duration, severity, aggravating and relieving factors
2. **History** — medicines, past illness, surgery, family history, allergies
3. **Examination** — temperature, pulse, BP, SpO2, weight, systemic findings
4. **Assessment** — provisional or differential diagnosis, investigations advised

The brochure promises “structured fields, free text or a mix — you choose”, so each section needs a visible structured/free-text toggle, and the chosen mode persists per doctor. A private-notes field sits in Assessment, marked with a clear indicator that it is excluded from the printed prescription.

### Left rail — patient context

Exactly the four items the brochure’s page 6 illustration names, in this order: current complaint, earlier visits, recorded allergies, current medicines. Recorded allergies pins to the top and does not scroll away. Earlier visits is a compact timeline where each entry opens today-vs-that-visit comparison, which is the follow-up promise from brochure page 8.

### Right rail — Medicine AI

Stacked AI reference cards, newest at top, maximum three visible before scroll. The rail header carries the standing disclaimer and a visible on/off control, because a doctor who distrusts it must be able to silence it without leaving the consultation. When offline the rail shows a single disabled state naming the reason — not an empty rail, which reads as a bug.

### Commit bar

Left: autosave status with the sync state (“Draft saved locally 14:32, queued for sync”). Right: Discard (ghost), Save draft (secondary), Sign and print (accent). Sign and print is the only accent button on the screen.

### Variants to draw

Four frames, not one:

1. **Online, default** — the reference
2. **Offline** — connection bar in offline state, AI rail disabled with reason, WhatsApp share disabled on the commit bar, everything else fully working. This frame is what proves Decision 1.
3. **Critical alert present** — allergy banner above the form, allergy chip in the patient header, the interacting medicine line flagged
4. **Masked** — patient header masked variant, as a nurse or billing role would see it

### Checks before sign-off

- Time the Rx path end to end with a real medicine name; it must land under 15 seconds
- Tab through the whole form with no mouse; focus must be unambiguous at every stop
- View at 1366 with no horizontal scroll
- Confirm no AI content can reach the prescription without an explicit insert
- Confirm the private notes field is visibly excluded from print

## Screen inventory

The inventory is organised around the 12-point vendor demo checklist in the feature-mapping research, so one file serves design, dev handoff and the sales demo. The demo column maps each screen to the checklist item it has to satisfy.

### Phase 1 — the spine

Eight screens that follow brochure page 2’s five steps end to end. This is the demo-able golden path and the handoff priority.

| # | Screen | Surface | Demo check |
| --- | --- | --- | --- |
| 1 | Register and search patient, with ABHA | Front desk | 1 |
| 2 | Token queue board | Front desk | 5 |
| 3 | Doctor day view and next patient | Doctor | 5 |
| 4 | Consultation workspace | Doctor | 2 |
| 5 | Prescription composer, voice and template | Doctor | 3 |
| 6 | Rx review, sign, seal, letterhead print | Doctor | 3 |
| 7 | Bill with GST, UPI, partial payment | Front desk | 6 |
| 8 | Follow-up and today-vs-last-visit compare | Doctor | 8 |

### Phase 2 — completing the clinic

| # | Screen | Surface | Demo check |
| --- | --- | --- | --- |
| 9 | Pharmacy Rx-to-bill queue, barcode | Pharmacy | 7 |
| 10 | Inventory: batch, expiry, low stock | Pharmacy | 7 |
| 11 | Lab and imaging orders, attach results | Doctor | 4 |
| 12 | Patient longitudinal timeline | Doctor | 1 |
| 13 | Daily cash reconciliation | Front desk | 6 |
| 14 | Prescription print set, three languages | Print | 3, 12 |

### Phase 3 — around the edges

| # | Screen | Surface | Demo check |
| --- | --- | --- | --- |
| 15 | Reports and multi-branch BI | Admin | — |
| 16 | Settings: letterhead, templates, fee splits | Admin | — |
| 17 | Roles, permissions, audit log | Admin | 10 |
| 18 | Clinic QR booking page | Patient app | 9 |
| 19 | Patient app: prescriptions and reminders | Patient app | 9 |
| 20 | Patient app: digital intake and consent | Patient app | 9 |
| 21 | Telehealth consultation | Doctor | 11 |

Checklist items 10 and 12 — role separation with audit logs, and the ABHA, GST, UPI and WhatsApp workflows — are cross-cutting rather than single screens. They are satisfied by the masked and offline variants carried across every phase, plus screens 17 and 14.

### Suggested sequence

With foundations and the core components already built:

1. Remaining components the spine needs: tab bar, section card, vitals row, medicine line item
2. Consultation workspace, all four variants
3. The rest of the spine, screens 1 to 3 and 5 to 8
4. Print artboards, since they change what the Rx composer must capture
5. Phase 2, then prototype wiring against the demo checklist

Phase 3 should wait until Phase 1 has been through a real OPD session with a doctor.

## Open questions

Eight things design cannot decide alone. The first three block the next build pass.

- [ ] **Which screens are already built?** The brochure marks the practice overview, the print and Rx screen and the Patient Care App as real screenshots, while the site advertises considerably more. Design needs the list of what is shipped, so the Figma extends the product rather than becoming a third conflicting source of truth.
- [ ] **Figma plan.** Professional or stay on Starter. This decides whether the four specialty editions can share one library, and whether Compact density and dark mode are designable at all.
- [ ] **Who else designs in this file?** Variable and component conventions are set; anyone joining needs them before they draw.
- [ ] **What exactly is offline-capable?** The brochure lists queue, case-taking, Rx editing and printing, pharmacy stock and GST billing. Design needs the real per-feature list, including whether a queued prescription can be signed offline, because that changes the commit bar.
- [ ] **ABHA status.** The site claims alignment; the vendor research notes ABHA linking is often stated but not live. Which ABHA actions are working today decides whether the registration screen shows a live linking flow or a stub.
- [ ] **Does the AI audit trail exist?** Decision 2 assumes insert and dismiss are logged against the signing clinician. If the backend does not record that, the UI is making a promise the system cannot keep.
- [ ] **How is masking actually scoped?** The role matrix behind DPDP masking — which roles see which identity fields, and whether exports follow the same rule.
- [ ] **Which specialty comes next?** If Ayurveda or Dental is close behind, the components should be built generic now rather than retrofitted later.

### Sources

- [VEAYOS ClinicalOS](https://veayos.com/) — product positioning, pricing, feature list, FAQ
- VEAYOS Allopathy brochure, EN v2 — brand, modules, mascots, Medicine AI features, offline scope
- Clinic Management / EMR Solutions (Allopathic), feature mapping — vendor landscape, feature coverage, India-specific checks, 12-point demo checklist
