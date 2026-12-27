import * as admin from "firebase-admin";
import * as logger from "firebase-functions/logger";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import * as geofire from "geofire-common";

// Push notifications for the `alerts` and `connections` the app writes.

export const RADIUS_M = 500;

/**
 * Functions that react to the database must run near it. Sahaay's database is
 * in "nam5" (US), whose functions region is us-central1.
 */
export const DATABASE_REGION = "us-central1";

/** Phones only report location while Sahaay runs, so allow an older one. */
export const LOCATION_MAX_AGE_MS = 24 * 60 * 60 * 1000;

/** Most phones one FCM multicast can reach. */
const MAX_HELPERS = 500;

export interface Helper {
  id: string;
  token: string;
  distanceM: number;
}

/** People near the alert who can get a push, nearest first. */
export function pickHelpers(
  users: { id: string; data: admin.firestore.DocumentData }[],
  center: [number, number],
  victimId: string,
  now: number,
): Helper[] {
  const helpers = new Map<string, Helper>();
  for (const { id, data } of users) {
    if (id === victimId || !data.fcm_token || !data.location) continue;
    if (data.is_available_for_help === false) continue;

    const lastActive = data.last_active?.toMillis?.() ?? 0;
    if (now - lastActive > LOCATION_MAX_AGE_MS) continue;

    // Geohash boxes reach past the circle, so check the real distance.
    const distanceM = Math.round(1000 * geofire.distanceBetween(
      [data.location.latitude, data.location.longitude], center));
    if (distanceM <= RADIUS_M) {
      helpers.set(id, { id, token: data.fcm_token, distanceM });
    }
  }
  return [...helpers.values()]
    .sort((a, b) => a.distanceM - b.distanceM)
    .slice(0, MAX_HELPERS);
}

function push(title: string, body: string, channelId: string) {
  return {
    notification: { title, body },
    android: {
      priority: "high" as const,
      notification: { channelId, sound: "default" },
    },
    apns: { payload: { aps: { sound: "default" } } },
  };
}

// ─── onAlertCreated ──────────────────────────────────────────────────────────
// Someone sent an SOS: tell people within 500 m, even if their app is closed.

export const onAlertCreated = onDocumentCreated(
  { document: "alerts/{alertId}", region: DATABASE_REGION },
  async (event) => {
    const alert = event.data?.data();
    if (!alert?.location || alert.status !== "active") return;

    const db = admin.firestore();
    const alertId = event.params.alertId;
    const victimId = alert.userId as string;
    const center: [number, number] =
      [alert.location.latitude, alert.location.longitude];

    const [victim, ...nearby] = await Promise.all([
      db.collection("users").doc(victimId).get(),
      ...geofire.geohashQueryBounds(center, RADIUS_M).map(([start, end]) =>
        db.collection("users").orderBy("geohash").startAt(start).endAt(end).get()),
    ]);

    const users = (nearby as admin.firestore.QuerySnapshot[])
      .flatMap((s) => s.docs.map((d) => ({ id: d.id, data: d.data() })));
    const helpers = pickHelpers(users, center, victimId, Date.now());
    if (helpers.length === 0) {
      logger.warn(`Alert ${alertId}: nobody nearby to notify`);
      return;
    }

    const name =
      (victim as admin.firestore.DocumentSnapshot).data()?.name || "Someone";
    const result = await admin.messaging().sendEachForMulticast({
      ...push("🚨 SOS Alert Nearby", `${name} needs help near you`, "sos_alerts"),
      tokens: helpers.map((h) => h.token),
      data: { type: "SOS_ALERT", alert_id: alertId, user_name: name },
    });
    logger.info(`Alert ${alertId}: ${result.successCount} notified, ` +
      `${result.failureCount} failed`);

    // Forget phones that no longer have the app.
    await Promise.all(result.responses.map((r, i) =>
      r.error?.code === "messaging/registration-token-not-registered"
        ? db.collection("users").doc(helpers[i].id)
          .update({ fcm_token: admin.firestore.FieldValue.delete() })
        : null));
  },
);

// ─── onConnectionCreated ─────────────────────────────────────────────────────
// A helper accepted: tell the person who asked.

export const onConnectionCreated = onDocumentCreated(
  { document: "connections/{connectionId}", region: DATABASE_REGION },
  async (event) => {
    const connection = event.data?.data();
    if (!connection?.victimId) return;

    const victim = await admin.firestore()
      .collection("users").doc(connection.victimId).get();
    const token = victim.data()?.fcm_token;
    if (!token) return;

    const name = connection.responderName || "Someone";
    await admin.messaging().send({
      ...push("✅ Help is on the way", `${name} is coming to help you`,
        "helper_updates"),
      token,
      data: { type: "RESPONDER_ACCEPTED", alert_id: connection.alertId ?? "" },
    });
  },
);
