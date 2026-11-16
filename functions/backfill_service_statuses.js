/**
 * One-off backfill: writes `reports/{id}.serviceStatuses` for incidents whose
 * responses were last written before the `syncServiceStatuses` trigger was
 * deployed. (New and changed responses are picked up by the trigger itself.)
 *
 * Usage (from /functions, with Application Default Credentials for the
 * project, e.g. `gcloud auth application-default login`):
 *   node backfill_service_statuses.js            # dry run
 *   node backfill_service_statuses.js --apply    # writes the summaries
 */
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const {summarise, SERVICE_STATUSES_FIELD} = require("./service_statuses");

const apply = process.argv.includes("--apply");

initializeApp();
const db = getFirestore();

/**
 * Builds the summaries of every response, grouped by report.
 * @return {Promise<Map<string, Object>>} reportID -> {serviceType: summary}.
 */
async function collect() {
  const snapshot = await db.collection("responses").get();
  const byReport = new Map();

  for (const doc of snapshot.docs) {
    const data = doc.data();
    const summary = summarise(doc.id, data);
    const reportId = (data.reportID || "").trim() ||
      doc.id.substring(0, doc.id.lastIndexOf("_"));

    if (summary.serviceType === "" || reportId === "") continue;

    const entry = byReport.get(reportId) || {};
    entry[summary.serviceType] = {
      ...summary,
      updatedAt: FieldValue.serverTimestamp(),
    };
    byReport.set(reportId, entry);
  }

  return byReport;
}

collect()
    .then(async (byReport) => {
      let written = 0;
      let missing = 0;

      for (const [reportId, statuses] of byReport) {
        const ref = db.collection("reports").doc(reportId);
        const report = await ref.get();

        if (!report.exists) {
          missing++;
          continue;
        }

        if (apply) await ref.update({[SERVICE_STATUSES_FIELD]: statuses});
        written++;
      }

      console.log(
          `${apply ? "Wrote" : "Would write"} ${written} report(s); ` +
          `${missing} response(s) point at a deleted report.`,
      );
      if (!apply) console.log("Dry run. Re-run with --apply to write.");
    })
    .catch((error) => {
      console.error(error);
      process.exitCode = 1;
    });
