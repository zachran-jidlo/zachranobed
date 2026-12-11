import { z } from "zod";
import { DocumentReference } from "firebase-admin/firestore";

export const EntityTypeSchema = z.enum(["DONOR", "RECIPIENT"]);

export const EntitySchema = z.object({
  /** Firestore document reference (added at runtime) */
  ref: z.any() as z.ZodType<DocumentReference>,
  /** Entity ID matching Firestore document ID */
  id: z.string(),
  /** Email address for contact */
  email: z.email(),
  /** Establishment display name */
  establishmentName: z.string(),
  /** Unique establishment identifier for DODO system */
  establishmentId: z.string(),
  /** Organization name */
  organization: z.string(),
  /** Entity type: DONOR or RECIPIENT */
  entityType: EntityTypeSchema,
  /** Contact phone number with country code */
  phone: z.string(),
  /** Responsible person's name */
  responsiblePerson: z.string(),
  /** City name */
  city: z.string(),
  /** Street name */
  street: z.string(),
  /** House/building number */
  houseNumber: z.string(),
  /** Postal code */
  postalCode: z.number(),
  /** Region (kraj), the full name as picked in Rowy */
  region: z.string().optional(),
  /** Optional note for delivery driver */
  noteForDriver: z.string().optional(),
  /** Optional monthly-report recipient settings (opt-in) */
  reporting: z
    .object({
      enabled: z.boolean(),
      emails: z.array(z.email()).default([]),
    })
    .optional()
    .catch(undefined),
});

export type EntityType = z.infer<typeof EntityTypeSchema>;
export type Entity = z.infer<typeof EntitySchema>;
