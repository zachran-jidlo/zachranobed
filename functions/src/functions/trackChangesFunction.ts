import {Timestamp} from "firebase-admin/firestore";
import {logger} from "firebase-functions/v2";
import {onDocumentWrittenWithAuthContext} from "firebase-functions/v2/firestore";
import {db} from "../config/firebase";
import {findChanges, resolveActor} from "../services/changeHistoryService";

/** How long history entries live before the TTL policy on `expireAt` removes them. */
const HISTORY_RETENTION_MS = 365 * 24 * 60 * 60 * 1000;

/** Events older than this are dropped, so a failing event does not retry for days. */
const MAX_EVENT_AGE_MS = 24 * 60 * 60 * 1000;

interface TrackChangesOptions {
  /** Also record the initial values when a document is created. */
  trackCreate?: boolean;
}

/**
 * Creates a trigger that records changes of the given top-level [fields] to a
 * `history` subcollection of the changed document.
 *
 * Each changed field gets its own entry with the full `before` and `after`
 * value, the event time and who made the change. Writes that touch none of the
 * fields are ignored.
 *
 * Gotchas:
 * - Field names are matched as stored in Firestore. Renaming a field in the
 *   app silently stops tracking it.
 * - Entry ids are derived from the event id, so a redelivered event
 *   overwrites its own entries instead of duplicating them.
 * - This is operational history, not a tamper-proof audit log. Anyone with
 *   Admin SDK or console access can change it.
 */
export function trackChanges(document: string, fields: string[], options: TrackChangesOptions = {}) {
  return onDocumentWrittenWithAuthContext({document, retry: true}, async (event) => {
    const change = event.data;
    if (!change) return;

    const changedAtMillis = Date.parse(event.time);
    if (Date.now() - changedAtMillis > MAX_EVENT_AGE_MS) {
      logger.error(`trackChanges: dropping stale event ${event.id} for ${event.document}`);
      return;
    }

    const before = change.before.exists ? change.before.data() : undefined;
    const after = change.after.exists ? change.after.data() : undefined;
    if (!before && !options.trackCreate) return;

    const changes = findChanges(before, after, fields);
    if (changes.length === 0) return;

    const actor = await resolveActor(event.authType, event.authId);
    const changedAt = Timestamp.fromMillis(changedAtMillis);
    const expireAt = Timestamp.fromMillis(changedAtMillis + HISTORY_RETENTION_MS);
    // Document ids cannot contain slashes.
    const eventKey = event.id.replace(/\//g, "_");
    const history = change.after.ref.collection("history");

    const batch = db.batch();
    for (const {field, before: beforeValue, after: afterValue} of changes) {
      batch.set(history.doc(`${eventKey}_${field}`), {
        field,
        before: beforeValue,
        after: afterValue,
        changedAt,
        expireAt,
        authType: event.authType,
        authId: event.authId ?? null,
        actor,
      });
    }
    await batch.commit();

    logger.info(
      `trackChanges: ${event.document} changed [${changes.map((c) => c.field).join(", ")}]` +
      ` by ${actor.kind} (${event.authType})`,
    );
  });
}
