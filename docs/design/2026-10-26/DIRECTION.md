# Ajadico approved visual direction

Date approved: 26 October 2026.

The user approved the visual direction across these three onboarding concepts
and asked to save it and extend it to other screens. This approves their shared
design language; no single concept was selected as the exclusive layout, and
the images are design references rather than implemented functionality.

Implementation clarification from the user: enhance the existing screens in
place. Keep former screens, workflows and features; do not replace the app or
remove controls to simplify the layout. Apply the approved visual language and
use easier English while preserving calculations, permissions and backend work.

- [Guided setup](ajadico-onboarding-guided-setup.png): clear task sequence,
  labelled forms, contextual next steps and one primary action.
- [Station overview](ajadico-onboarding-station-overview.png): dark forest
  navigation, calm operational lists and station-specific next tasks.
- [Forecourt planner](ajadico-onboarding-forecourt-planner.png): clear tank-to-nozzle
  relationships and a contextual inspector alongside the working area.

## Shared visual rules

Teal interaction color `#0F7B6C`, forest navigation, deep ink `#1C302A`, warm
off-white surfaces, readable sans-serif typography, modest corners, restrained
outline icons and generous spacing. Prefer rows, separators and clear hierarchy
over grids of ornamental cards. Use a distinct primary action for each task.
Translate backend and deployment details into relevant business outcomes.
Use the existing project logo when implementing; generated concept wordmarks
are layout examples, not approval to replace the company identity.

Maintain consistent design across phone, shared tablet and desktop surfaces;
adapt the arrangement to the role and task rather than shrinking the desktop.

## Requirements grounding

Use `Filling_Station_BRD_v3_Readable_Review.docx` as the business source.
Five current stations with future expansion, separate branch accounts and a
central company view. Named staff, branch responsibilities, support for a
combined manager/cashier role, carried opening readings and auditable handovers.
Configure PMS/AGO, fixed/interlocked tank mappings and genuine opening values.
Distinguish cash, POS card, POS-account transfers, company-bank transfers and
credit. Verification and Senior's bank confirmation remain distinct processes.
Measured stock and calculated stock must remain distinct. Keep undecided
accounting rules and rollout scope explicitly unresolved.

## Operational screen concepts

The approved direction has been extended into three complementary screen
concepts, rather than three competing visual styles:

- [Attendant shift workspace — tablet](proposal-attendant-shift-tablet.png):
  carried opening readings, an obvious closing-reading action and payment routes
  kept separate from approved credit.
- [Cashier verification — desktop](proposal-cashier-verification-desktop.png):
  review queue, expected/accounted values, evidence and unresolved decisions.
  A matching total does not automatically permit verification when evidence is
  missing, and this is distinct from Senior's bank confirmation.
- [Manager overview — phone](proposal-manager-overview-phone.png): outstanding
  reviews, calculated versus measured stock and access suitable for a person
  holding both manager and cashier responsibilities.

These new screens are proposals for feedback, not automatically approved final
layouts or implemented app features. Example names, dates and amounts are
illustrative and must never be written to production. Live implementation must
use actual records, reconcile evidence dates with their transactions, preserve
the existing logo and enforce branch/role permissions on every action. Concept
icons or selector chevrons do not approve broader access, and multi-role support
requires real permission-model implementation rather than a cosmetic label.
