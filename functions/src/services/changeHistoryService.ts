import {isDeepStrictEqual} from "node:util";
import {getAuth} from "firebase-admin/auth";
import {DocumentData, DocumentReference, Timestamp} from "firebase-admin/firestore";
import {AuthType} from "firebase-functions/v2/firestore";

/**
 * Who made a change, as far as the trigger can tell.
 *
 * - entity: an app user whose account has the `entityId` claim.
 * - admin: an account with Rowy `roles`, usually an edit in Rowy.
 * - system: a service account, for example our Cloud Functions or Rowy actions.
 * - unknown: anything else, such as a deleted account or a console edit.
 */
export type ActorKind = "entity" | "admin" | "system" | "unknown";

export interface Actor {
  kind: ActorKind;
  entityId?: string;
}

export interface FieldChange {
  field: string;
  before: unknown;
  after: unknown;
}

/**
 * Returns the tracked fields whose value differs between the two versions.
 *
 * A missing document or field counts as null. Array order matters, so a list
 * that only got reordered is reported as a change.
 */
export function findChanges(
  before: DocumentData | undefined,
  after: DocumentData | undefined,
  fields: string[],
): FieldChange[] {
  return fields.flatMap((field) => {
    const beforeValue = before?.[field] ?? null;
    const afterValue = after?.[field] ?? null;
    if (isDeepStrictEqual(normalize(beforeValue), normalize(afterValue))) {
      return [];
    }
    return [{field, before: beforeValue, after: afterValue}];
  });
}

/**
 * Turns Firestore classes into plain values so that deep equality compares
 * data and not object internals.
 */
function normalize(value: unknown): unknown {
  if (value instanceof Timestamp) return value.toMillis();
  if (value instanceof DocumentReference) return value.path;
  if (Array.isArray(value)) return value.map(normalize);
  if (value !== null && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, normalize(item)]),
    );
  }
  return value;
}

// Claims change rarely, so caching per instance is fine.
const actorCache = new Map<string, Actor>();

/**
 * Resolves the principal of a Firestore event to an `Actor`.
 *
 * The docs do not say which `authType` a client SDK write gets, so this does
 * not branch on it. It looks the id up in Firebase Auth instead.
 */
export async function resolveActor(authType: AuthType, authId: string | undefined): Promise<Actor> {
  if (!authId) {
    return {kind: authType === "system" || authType === "service_account" ? "system" : "unknown"};
  }
  if (authType === "service_account" || authId.endsWith(".gserviceaccount.com")) {
    return {kind: "system"};
  }

  const cached = actorCache.get(authId);
  if (cached) return cached;

  let actor: Actor;
  try {
    const user = await getAuth().getUser(authId);
    const claims = user.customClaims ?? {};
    const entityId = typeof claims.entityId === "string" ? claims.entityId : undefined;
    const hasRoles = Array.isArray(claims.roles) && claims.roles.length > 0;
    if (hasRoles) {
      actor = entityId ? {kind: "admin", entityId} : {kind: "admin"};
    } else if (entityId) {
      actor = {kind: "entity", entityId};
    } else {
      actor = {kind: "unknown"};
    }
  } catch (error) {
    // A missing user or an id that is not a uid will never resolve, so
    // retrying would not help. Anything else is likely transient.
    const code = (error as {code?: unknown}).code;
    if (typeof code === "string" && code.startsWith("auth/")) {
      return {kind: "unknown"};
    }
    throw error;
  }

  actorCache.set(authId, actor);
  return actor;
}
