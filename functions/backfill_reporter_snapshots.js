/**
 * One-off backfill for reporter snapshots (see verified_snapshot.js).
 *
 * For every account that is ALREADY approved it makes sure a snapshot exists
 * (a "legacy" one is taken from the current profile when there is none; that
 * is the best that can be done for accounts verified before this feature),
 * then stamps `reporterSnapshot` onto each of that user's reports that has
 * none. Reports that already carry a snapshot are never touched.
 *
 * Run it once right after deploying the functions and the new rules.
 *
 * Usage (from /functions, with Application Default Credentials):
 *   node backfill_reporter_snapshots.js          # dry run: counts only
 *   node backfill_reporter_snapshots.js --apply  # writes
 */
const {initializeApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const apply = process.argv.includes("--apply");

initializeApp();
const db = getFirestore();

const {
  isApproved,
  latestSnapshot,
  reportCopyOf,
  stampReportOnce,
} = require("./verified_snapshot");

(async () => {
  console.log(apply ? "APPLYING" : "DRY RUN (pass --apply to write)");

  const users = await db.collection("users").get();
  let verified = 0;
  let reportsToStamp = 0;
  let stamped = 0;

  for (const user of users.docs) {
    const data = user.data();
    if (!isApproved(data.verificationStatus)) continue;
    verified++;

    const reports = await db.collection("reports")
        .where("userID", "==", user.id).get();
    const todo = reports.docs.filter((d) => !d.get("reporterSnapshot"));
    reportsToStamp += todo.length;

    if (!apply || todo.length === 0) continue;

    const snapshot = await latestSnapshot(user.id, data);
    if (!snapshot) {
      console.log(`  ${user.id}: no usable name, skipped`);
      continue;
    }

    const copy = reportCopyOf(snapshot.id, snapshot.data);
    for (const report of todo) {
      if (await stampReportOnce(report.ref, copy)) stamped++;
    }
  }

  console.log(
      `${verified} verified accounts, ${reportsToStamp} reports without a ` +
      `snapshot, ${stamped} ${apply ? "stamped" : "would be stamped"}.`);
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
