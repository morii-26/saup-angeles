/**
 * One-off backfill for the isOnDuty / isAvailable split on `responders`.
 *
 * Before the split, the manual Off Duty switch was stored as
 * `isAvailable: false` with no `currentReportID`, which is indistinguishable
 * from a dispatch lock by field alone. After the split:
 *   - `isOnDuty`   is the duty roster flag (switch / schedule),
 *   - `isAvailable` is only the dispatch lock (false while on an incident).
 *
 * For every responder doc WITHOUT `isOnDuty`:
 *   - active, isAvailable === false, no currentReportID  -> a legacy manual
 *     switch-off: sets isOnDuty: false, isAvailable: true
 *   - anything else                                       -> isOnDuty: true
 * Docs that already have `isOnDuty` are left alone, so it is safe to re-run.
 * (The web app treats a missing isOnDuty as on duty, so skipping this script
 * only leaves old switched-off responders showing as Off Duty via the
 * !isAvailable fallback until a dispatcher toggles them.)
 *
 * Usage (from /functions, with Application Default Credentials for the
 * project, e.g. `gcloud auth application-default login`):
 *   node backfill_is_on_duty.js            # dry run: prints what would change
 *   node backfill_is_on_duty.js --apply    # writes the fields
 */
const {initializeApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const apply = process.argv.includes("--apply");

initializeApp();
const db = getFirestore();

/**
 * Scans `responders` and fills in isOnDuty where it is missing.
 * @return {Promise<void>} Resolves when the scan (and any writes) finished.
 */
async function backfill() {
  const snapshot = await db.collection("responders").get();
  const legacyOff = [];
  let toOnDuty = 0;
  let alreadyOk = 0;

  let batch = db.batch();
  let pending = 0;

  const queue = async (ref, update) => {
    if (!apply) return;
    batch.update(ref, update);
    if (++pending === 400) {
      await batch.commit();
      batch = db.batch();
      pending = 0;
    }
  };

  for (const doc of snapshot.docs) {
    const data = doc.data();

    if (typeof data.isOnDuty === "boolean") {
      alreadyOk++;
      continue;
    }

    const onIncident =
      typeof data.currentReportID === "string" &&
      data.currentReportID.trim() !== "";

    if (data.isActive !== false && data.isAvailable === false && !onIncident) {
      legacyOff.push(`${doc.id} (${data.fullName || "no name"})`);
      await queue(doc.ref, {isOnDuty: false, isAvailable: true});
    } else {
      toOnDuty++;
      await queue(doc.ref, {isOnDuty: true});
    }
  }

  if (apply && pending > 0) await batch.commit();

  console.log(`responders: ${snapshot.size} scanned`);
  console.log(`  already have isOnDuty:        ${alreadyOk}`);
  console.log(`  -> isOnDuty: true:            ${toOnDuty}`);
  console.log(`  -> legacy off duty (false):   ${legacyOff.length}`);
  legacyOff.forEach((line) => console.log(`       ${line}`));
  console.log(apply ? "Applied." : "Dry run only. Re-run with --apply.");
}

backfill().catch((error) => {
  console.error(error);
  process.exit(1);
});
