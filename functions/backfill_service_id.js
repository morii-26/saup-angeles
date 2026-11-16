/**
 * One-off backfill: copies assignedAgencyID -> serviceID on `dispatcher` and
 * `responders` docs that predate the field. firestore.rules read `serviceID`
 * to find a dispatcher's station, so a dispatcher without it can't read their
 * queue. Docs with no assignedAgencyID (created before agencies existed) are
 * listed, not changed: a Super Admin has to assign them a station.
 *
 * Usage (from /functions, with Application Default Credentials for the
 * project, e.g. `gcloud auth application-default login`):
 *   node backfill_service_id.js            # dry run: prints what would change
 *   node backfill_service_id.js --apply    # writes serviceID
 */
const {initializeApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const apply = process.argv.includes("--apply");

initializeApp();
const db = getFirestore();

const clean = (v) => (typeof v === "string" ? v.trim() : "");

/**
 * Backfills serviceID on every doc of one collection that lacks it.
 * @param {string} collection The collection to scan.
 * @return {Promise<void>} Resolves when the scan (and any writes) finished.
 */
async function backfill(collection) {
  const snapshot = await db.collection(collection).get();
  let toUpdate = 0;
  let alreadyOk = 0;
  const noStation = [];

  let batch = db.batch();
  let pending = 0;

  for (const doc of snapshot.docs) {
    const data = doc.data();
    const serviceID = clean(data.serviceID);
    const agencyId = clean(data.assignedAgencyID);

    if (serviceID) {
      alreadyOk++;
    } else if (agencyId) {
      toUpdate++;
      if (apply) {
        batch.update(doc.ref, {serviceID: agencyId});
        if (++pending === 400) {
          await batch.commit();
          batch = db.batch();
          pending = 0;
        }
      }
    } else {
      noStation.push(doc.id);
    }
  }

  if (apply && pending > 0) await batch.commit();

  console.log(
      `${collection}: ${snapshot.size} docs, ${alreadyOk} already have ` +
      `serviceID, ${toUpdate} ${apply ? "updated" : "would be updated"}, ` +
      `${noStation.length} have no station`);
  if (noStation.length) console.log(`  no station: ${noStation.join(", ")}`);
}

(async () => {
  console.log(apply ? "APPLYING" : "DRY RUN (pass --apply to write)");
  await backfill("dispatcher");
  await backfill("responders");
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
