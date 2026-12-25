const send = jest.fn();
const sendEachForMulticast = jest.fn();
const update = jest.fn();
let userDocs: Record<string, any> = {};

jest.mock("firebase-admin", () => {
  const snapshot = (id: string) => ({ id, data: () => userDocs[id] });
  const query: any = {
    orderBy: () => query,
    startAt: () => query,
    endAt: () => query,
    get: async () => ({ docs: Object.keys(userDocs).map(snapshot) }),
    doc: (id: string) => ({
      get: async () => snapshot(id),
      update: (data: unknown) => update(id, data),
    }),
  };
  const firestore: any = () => ({ collection: () => query });
  firestore.FieldValue = { delete: () => "DELETE" };
  return {
    firestore,
    messaging: () => ({ send, sendEachForMulticast }),
  };
});

import { onAlertCreated, onConnectionCreated, pickHelpers } from "./alerts";

const here: [number, number] = [28.3639, 75.587];
const now = Date.now();
const ago = (ms: number) => ({ toMillis: () => now - ms });
const HOUR = 60 * 60 * 1000;

/** A user this many metres north of the SOS. */
const user = (metres: number, extra = {}) => ({
  fcm_token: `token-${metres}`,
  location: { latitude: here[0] + metres / 111320, longitude: here[1] },
  last_active: ago(HOUR),
  ...extra,
});
const pick = (users: Record<string, any>) =>
  pickHelpers(Object.entries(users).map(([id, data]) => ({ id, data })),
    here, "victim", now).map((h) => h.id);

beforeEach(() => {
  jest.clearAllMocks();
  userDocs = {};
});

describe("pickHelpers", () => {
  test("keeps people within 500 m, nearest first", () => {
    expect(pick({ far: user(700), b: user(450), a: user(50) }))
      .toEqual(["a", "b"]);
  });

  test("skips the person who sent the SOS", () => {
    expect(pick({ victim: user(0) })).toEqual([]);
  });

  test("skips people who opted out, have no token, or have no location", () => {
    expect(pick({
      optedOut: user(10, { is_available_for_help: false }),
      noToken: user(10, { fcm_token: undefined }),
      noPlace: user(10, { location: undefined }),
    })).toEqual([]);
  });

  test("uses a location from earlier today but not from last week", () => {
    expect(pick({
      today: user(10, { last_active: ago(20 * HOUR) }),
      lastWeek: user(10, { last_active: ago(7 * 24 * HOUR) }),
      never: user(10, { last_active: undefined }),
    })).toEqual(["today"]);
  });
});

describe("onAlertCreated", () => {
  const run = (alert: object) => (onAlertCreated as any).run({
    params: { alertId: "alert-1" },
    data: { data: () => alert },
  });
  const alert = {
    userId: "victim",
    status: "active",
    location: { latitude: here[0], longitude: here[1] },
  };

  test("notifies nearby phones and removes dead tokens", async () => {
    userDocs = { victim: { name: "Asha" }, near: user(100), gone: user(200) };
    sendEachForMulticast.mockResolvedValue({
      successCount: 1,
      failureCount: 1,
      responses: [{ success: true }, {
        success: false,
        error: { code: "messaging/registration-token-not-registered" },
      }],
    });
    await run(alert);

    const message = sendEachForMulticast.mock.calls[0][0];
    expect(message.tokens).toEqual(["token-100", "token-200"]);
    expect(message.notification.body).toBe("Asha needs help near you");
    expect(message.android.priority).toBe("high");
    expect(message.data)
      .toEqual({ type: "SOS_ALERT", alert_id: "alert-1", user_name: "Asha" });
    expect(update.mock.calls).toEqual([["gone", { fcm_token: "DELETE" }]]);
  });

  test("sends nothing when nobody is near", async () => {
    userDocs = { victim: {}, far: user(5000) };
    await run(alert);
    expect(sendEachForMulticast).not.toHaveBeenCalled();
  });

  test("ignores an alert without a location", async () => {
    userDocs = { near: user(100) };
    await run({ ...alert, location: undefined });
    expect(sendEachForMulticast).not.toHaveBeenCalled();
  });
});

describe("onConnectionCreated", () => {
  test("tells the person who asked", async () => {
    userDocs = { victim: { fcm_token: "victim-token" } };
    await (onConnectionCreated as any).run({
      params: { connectionId: "c1" },
      data: {
        data: () => ({
          victimId: "victim", responderName: "Ravi", alertId: "alert-1",
        }),
      },
    });
    const message = send.mock.calls[0][0];
    expect(message.token).toBe("victim-token");
    expect(message.notification.body).toBe("Ravi is coming to help you");
  });
});
