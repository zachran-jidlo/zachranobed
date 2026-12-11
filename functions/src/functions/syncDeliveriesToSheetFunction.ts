import { logger } from "firebase-functions/v2";
import { DateTime } from "luxon";
import {
  SheetValue,
  appendRows,
  getSheetsClient,
  readColumn,
  safeSheetText,
} from "../services/sheetsService";
import { getDeliveriesByDateAndStates } from "../services/deliveryService";
import { clearEntityCache, getEntities } from "../services/entityService";
import { deliveriesSheetIds, deliveriesSheetTab } from "../config/firebase";
import { TIMEZONE } from "../config/constants";
import { Delivery, Entity } from "../models";

/** Column holding the delivery id, which is what makes the sync idempotent. */
export const ID_COLUMN = "B";

/** One meal entry embedded in a delivery. Both counts are mutually exclusive. */
interface MealInDelivery {
  count?: number | null;
  packagesCount?: number | null;
}

export interface SyncDeliveriesStats {
  date: string;
  deliveries: number;
  appended: number;
  skipped: number;
}

/**
 * Mirror one day of completed deliveries into the report sheet, one row per
 * delivery. Each year has its own spreadsheet, picked by the synced date.
 *
 * Append-only and keyed on the delivery id, so re-running a date adds nothing.
 * Later edits to a delivery reach its row through updateDeliverySheetRow.
 *
 * The tab is expected to already have its header row. Column order here has to
 * match it, nothing validates that.
 *
 * @param {Date} date - The day to sync.
 * @return {Promise<SyncDeliveriesStats>} What was written.
 */
export async function syncDeliveriesToSheet(
  date: Date,
): Promise<SyncDeliveriesStats> {
  const dateIso = DateTime.fromJSDate(date).setZone(TIMEZONE).toISODate() ?? "";
  const empty: SyncDeliveriesStats = {
    date: dateIso,
    deliveries: 0,
    appended: 0,
    skipped: 0,
  };

  const year = DateTime.fromJSDate(date).setZone(TIMEZONE).year;
  const spreadsheetId = deliveriesSheetIdForYear(year, "syncDeliveriesToSheet");
  if (!spreadsheetId) {
    return empty;
  }
  const tab = deliveriesSheetTab.value();

  logger.info(`syncDeliveriesToSheet: syncing ${dateIso}`);

  try {
    const deliveries = (
      await getDeliveriesByDateAndStates(date, ["DONE"])
    ).filter((delivery) => delivery.type === "FOOD_DELIVERY");

    if (deliveries.length === 0) {
      logger.info(`syncDeliveriesToSheet: no deliveries on ${dateIso}`);
      return empty;
    }

    const entityById = new Map(
      (await getEntities()).map((entity) => [entity.id, entity]),
    );

    const rows = deliveries
      .map((delivery) => toRow(delivery, entityById))
      .sort(compareRows);

    const client = getSheetsClient();
    const idColumn = await readColumn(client, spreadsheetId, tab, ID_COLUMN);
    const knownIds = new Set(idColumn.filter((id) => id));

    const toAppend: SheetValue[][] = [];
    let skipped = 0;
    for (const row of rows) {
      if (knownIds.has(row.deliveryId)) {
        skipped++;
        continue;
      }
      toAppend.push(toSheetValues(row));
    }

    await appendRows(client, spreadsheetId, tab, toAppend);

    const appended = rows.length - skipped;
    logger.info(
      `syncDeliveriesToSheet: complete for ${dateIso} — deliveries: ${rows.length}, appended: ${appended}, skipped: ${skipped}`,
    );

    return {
      date: dateIso,
      deliveries: rows.length,
      appended,
      skipped,
    };
  } finally {
    clearEntityCache();
  }
}

/**
 * Find the spreadsheet for a year in DELIVERIES_SHEET_IDS.
 *
 * An empty param means the report is off, for example on dev. A year that is
 * missing from a non-empty param is logged as an error, so a forgotten new
 * year shows up in the logs on its first day.
 *
 * @param {number} year - Year of the delivery date, in the app timezone.
 * @param {string} caller - Name used in log messages.
 * @return {string | undefined} Spreadsheet id, or undefined to skip the write.
 */
export function deliveriesSheetIdForYear(
  year: number,
  caller: string,
): string | undefined {
  const raw = deliveriesSheetIds.value();
  if (!raw.trim()) {
    logger.warn(`${caller}: DELIVERIES_SHEET_IDS is not set, skipped`);
    return undefined;
  }

  const spreadsheetId = parseSheetIds(raw).get(year);
  if (!spreadsheetId) {
    logger.error(`${caller}: DELIVERIES_SHEET_IDS has no spreadsheet for ${year}, skipped`);
  }
  return spreadsheetId;
}

/**
 * Parse "2026:<id>,2027:<id>" into a map from year to spreadsheet id.
 *
 * Throws on a malformed entry or a repeated year. A typo in the config should
 * fail loudly, not send rows to the wrong place.
 *
 * @param {string} raw - Param value.
 * @return {Map<number, string>} Spreadsheet id by year.
 */
export function parseSheetIds(raw: string): Map<number, string> {
  const ids = new Map<number, string>();
  for (const entry of raw.split(",")) {
    const match = /^\s*(\d{4})\s*:\s*([\w-]+)\s*$/.exec(entry);
    if (!match) {
      throw new Error(`DELIVERIES_SHEET_IDS: invalid entry "${entry.trim()}"`);
    }
    const year = Number(match[1]);
    if (ids.has(year)) {
      throw new Error(`DELIVERIES_SHEET_IDS: year ${year} is listed twice`);
    }
    ids.set(year, match[2]);
  }
  return ids;
}

/** One sheet row, before it is flattened into cells. */
export interface DeliveryRow {
  date: string;
  deliveryId: string;
  donorId: string;
  recipientId: string;
  donorName: string;
  donorOrganization: string;
  donorCity: string;
  donorRegion: string;
  recipientName: string;
  carrierId: string;
  portions: number;
  packages: number;
}

/**
 * Build a row from a delivery.
 *
 * A delivery that recorded no meals still gets a row, with zeros. It is real
 * information, and dropping it would make the sheet disagree with Firestore
 * about how many deliveries happened.
 */
export function toRow(
  delivery: Delivery,
  entityById: Map<string, Entity>,
): DeliveryRow {
  const donor = entityById.get(delivery.donorId);
  const recipient = entityById.get(delivery.recipientId);
  const meals = (delivery.meals ?? []) as MealInDelivery[];

  return {
    date:
      DateTime.fromJSDate(delivery.deliveryDate.toDate())
        .setZone(TIMEZONE)
        .toISODate() ?? "",
    deliveryId: delivery.ref.id,
    donorId: delivery.donorId,
    recipientId: delivery.recipientId,
    donorName: donor?.establishmentName ?? "",
    donorOrganization: donor?.organization ?? "",
    donorCity: donor?.city ?? "",
    donorRegion: donor?.region ?? "",
    recipientName: recipient?.establishmentName ?? "",
    carrierId: delivery.carrierId ?? "",
    portions: sumCounts(meals, (meal) => meal.count),
    packages: sumCounts(meals, (meal) => meal.packagesCount),
  };
}

/** Flatten a row into cells, in the column order of the header row. */
export function toSheetValues(row: DeliveryRow): SheetValue[] {
  return [
    row.date,
    row.deliveryId,
    row.donorId,
    row.recipientId,
    safeSheetText(row.donorName),
    safeSheetText(row.donorOrganization),
    safeSheetText(row.donorCity),
    safeSheetText(row.donorRegion),
    safeSheetText(row.recipientName),
    row.carrierId,
    row.portions,
    row.packages,
  ];
}

/** Sum one of the meal counters, ignoring entries that do not use it. */
function sumCounts(
  meals: MealInDelivery[],
  pick: (meal: MealInDelivery) => number | null | undefined,
): number {
  return meals.reduce((total, meal) => {
    const value = pick(meal);
    return typeof value === "number" && Number.isFinite(value) ? total + value : total;
  }, 0);
}

/** Deterministic order, so a re-run of the same day produces the same rows. */
function compareRows(a: DeliveryRow, b: DeliveryRow): number {
  return a.date === b.date ?
    a.deliveryId.localeCompare(b.deliveryId) :
    a.date.localeCompare(b.date);
}
