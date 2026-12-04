import { onDocumentCreated } from "firebase-functions/v2/firestore";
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
 * Builds the notification body. It lists each returned box type with its
 * count. Types follow the order of the foodBoxes collection, the same order
 * the app uses. A type without a name, or one missing from the collection,
 * is shown by its id. Without any counts, the body has no list.
 * @param {unknown} foodBoxes - The raw foodBoxes value of the delivery.
 * @return {Promise<string>} The notification body.
 */
async function buildBody(foodBoxes: unknown): Promise<string> {
  const counts = sumReturnedBoxes(foodBoxes);
  const types = await db.collection("foodBoxes").get();

  const parts: string[] = [];
  types.docs.forEach((doc) => {
    const count = counts.get(doc.id) ?? 0;
    if (count > 0) {
      const name = doc.data().name;
      const label = typeof name === "string" && name.trim() !== "" ? name : doc.id;
      parts.push(`${count}× ${label}`);
    }
    counts.delete(doc.id);
  });

  counts.forEach((count, id) => {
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
 * Is triggered when a document is created in the "deliveries" collection.
 * Notifies the canteen about the shipment of boxes, with the count of each
 * returned box type. If the counts cannot be built, the notification is sent
 * without them.
 */
export const notifyCanteenAboutBoxShippmentV2 = onDocumentCreated(
  "deliveries/{id}",
  async (event): Promise<void> => {
    const data = event.data;
    if (!data) {
      logger.warn("notifyCanteenAboutBoxShippmentV2: no data associated with the event");
      return;
    }
    const delivery = data.data();
    if (delivery.type !== "BOX_DELIVERY") {
      return;
    }

    const donorId = delivery.donorId;
    try {
      const entityDoc = await db.collection("entities").doc(donorId).get();
      if (!entityDoc.exists) {
        logger.error(`notifyCanteenAboutBoxShippmentV2: entity not found for donorId ${donorId}`);
        return;
      }
      const fcmTokens = entityDoc.data()!.fcmTokens;

      let body = BODY;
      try {
        body = await buildBody(delivery.foodBoxes);
      } catch (error) {
        logger.warn(
          "notifyCanteenAboutBoxShippmentV2: could not build box counts, sending without them",
          error,
        );
      }

      await sendNotificationsAndCleanup(
        donorId,
        fcmTokens,
        TITLE,
        body,
        "DONOR_BOX_DELIVERY",
        donorId,
        delivery.recipientId
      );
    } catch (error) {
      logger.error("notifyCanteenAboutBoxShippmentV2: error sending push notification", error);
    }
  }
);
