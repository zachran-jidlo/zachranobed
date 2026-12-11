import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { logger } from "firebase-functions/v2";
import { db } from "../../config/firebase";
import { DeliveryFoodBox, DeliveryFoodBoxSchema } from "../../models";
import { sendNotificationsAndCleanup } from "../../services/notificationService";

const TITLE = "Potvrzení svozu krabiček";
const BODY = "Charita Vám vrací krabičky.";
const BODY_WITH_COUNTS_PREFIX = "Charita Vám vrací krabičky:";

/**
 * Parses the foodBoxes array of a delivery and sums the counts per box type.
 * Invalid items are skipped.
 * @param {unknown} foodBoxes - The raw foodBoxes value of the delivery.
 * @return {Map<string, number>} Total count per box type id.
 */
function sumReturnedBoxes(foodBoxes: unknown): Map<string, number> {
  const counts = new Map<string, number>();
  if (!Array.isArray(foodBoxes)) {
    return counts;
  }

  foodBoxes.forEach((item) => {
    const parsed = DeliveryFoodBoxSchema.safeParse(item);
    if (!parsed.success) {
      logger.warn("notifyCanteenAboutBoxShippmentV2: invalid foodBox item", item);
      return;
    }
    const box: DeliveryFoodBox = parsed.data;
    counts.set(box.foodBoxId, (counts.get(box.foodBoxId) ?? 0) + box.count);
  });
  return counts;
}

/**
 * Returns how many boxes of each type were added between two versions of the
 * foodBoxes array. Types whose count did not grow are left out.
 * @param {unknown} before - The raw foodBoxes value before the update.
 * @param {unknown} after - The raw foodBoxes value after the update.
 * @return {Map<string, number>} Added count per box type id.
 */
function addedBoxes(before: unknown, after: unknown): Map<string, number> {
  const previous = sumReturnedBoxes(before);
  const added = new Map<string, number>();
  sumReturnedBoxes(after).forEach((count, id) => {
    const difference = count - (previous.get(id) ?? 0);
    if (difference > 0) {
      added.set(id, difference);
    }
  });
  return added;
}

/**
 * Builds the notification body. It lists each box type with its count. Types
 * follow the order of the foodBoxes collection, the same order the app uses.
 * A type without a name, or one missing from the collection, is shown by its
 * id. Without any counts, the body has no list.
 * @param {Map<string, number>} counts - Count per box type id.
 * @return {Promise<string>} The notification body.
 */
async function buildBody(counts: Map<string, number>): Promise<string> {
  const remaining = new Map(counts);
  const types = await db.collection("foodBoxes").get();

  const parts: string[] = [];
  types.docs.forEach((doc) => {
    const count = remaining.get(doc.id) ?? 0;
    if (count > 0) {
      const name = doc.data().name;
      const label = typeof name === "string" && name.trim() !== "" ? name : doc.id;
      parts.push(`${count}× ${label}`);
    }
    remaining.delete(doc.id);
  });

  remaining.forEach((count, id) => {
    if (count > 0) {
      parts.push(`${count}× ${id}`);
    }
  });

  if (parts.length === 0) {
    return BODY;
  }
  return `${BODY_WITH_COUNTS_PREFIX} ${parts.join(", ")}.`;
}

/**
 * Sends the box return notification to the donor of the delivery. If the
 * counts cannot be built, the notification is sent without them.
 * @param {FirebaseFirestore.DocumentData} delivery - The delivery data.
 * @param {Map<string, number>} counts - Count per box type id to list.
 * @return {Promise<void>} Resolves when the notification is sent.
 */
async function notifyDonor(
  delivery: FirebaseFirestore.DocumentData,
  counts: Map<string, number>,
): Promise<void> {
  const source = "notifyCanteenAboutBoxShippmentV2";
  const donorId = delivery.donorId;
  try {
    const entityDoc = await db.collection("entities").doc(donorId).get();
    if (!entityDoc.exists) {
      logger.error(`${source}: entity not found for donorId ${donorId}`);
      return;
    }
    const fcmTokens = entityDoc.data()!.fcmTokens ?? {};

    let body = BODY;
    try {
      body = await buildBody(counts);
    } catch (error) {
      logger.warn(`${source}: could not build box counts, sending without them`, error);
    }

    await sendNotificationsAndCleanup(
      donorId,
      fcmTokens,
      TITLE,
      body,
      "DONOR_BOX_DELIVERY",
      donorId,
      delivery.recipientId,
    );
  } catch (error) {
    logger.error(`${source}: error sending push notification`, error);
  }
}

/**
 * Is triggered when a document in the "deliveries" collection is created or
 * updated. Notifies the canteen about the boxes the charity sends, with the
 * count of each box type. A new box return lists all its boxes. When the
 * charity sends more boxes on the same day, the app adds them to the existing
 * return, and the notification lists only the added boxes. Updates that do
 * not add any boxes are ignored.
 */
export const notifyCanteenAboutBoxShippmentV2 = onDocumentWritten(
  "deliveries/{id}",
  async (event): Promise<void> => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!after || after.type !== "BOX_DELIVERY") {
      return;
    }

    const added = addedBoxes(before?.foodBoxes, after.foodBoxes);
    const isNewReturn = !before;
    if (!isNewReturn && added.size === 0) {
      return;
    }

    await notifyDonor(after, added);
  }
);
