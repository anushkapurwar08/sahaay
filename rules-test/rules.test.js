import { after, before, beforeEach, test } from "node:test";
import { readFileSync } from "node:fs";
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection, doc, getDoc, getDocs, increment, limit, orderBy, query,
  serverTimestamp, setDoc, updateDoc, where, writeBatch,
} from "firebase/firestore";

// These writes and queries copy what the app sends.

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-sahaay",
    firestore: {
      rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8"),
    },
  });
});
after(() => env.cleanup());
beforeEach(() => env.clearFirestore());

const ASHA = "asha-uid-123456";
const RAVI = "ravi-uid-123456";
const MEERA = "meera-uid-12345";
const as = (uid) => env.authenticatedContext(uid).firestore();
const signedOut = () => env.unauthenticatedContext().firestore();
const seed = (path, data) => env.withSecurityRulesDisabled((c) =>
  setDoc(doc(c.firestore(), path), data));

const post = (uid, extra = {}) => ({
  communityId: "delhi",
  communityHandle: "delhi",
  authorId: uid,
  authorHandle: `u/${uid.slice(0, 8)}`,
  content: "Street light is broken",
  isAnonymous: false,
  sameCount: 0,
  commentCount: 0,
  createdAt: serverTimestamp(),
  ...extra,
});
const comment = (uid, extra = {}) => ({
  postId: "p1",
  communityId: "delhi",
  authorId: uid,
  authorHandle: "Anonymous",
  content: "Same here",
  isAnonymous: true,
  createdAt: serverTimestamp(),
  ...extra,
});
const conversation = (from, to, extra = {}) => ({
  participantIds: [from, to],
  participantHandles: { [from]: `u/${from.slice(0, 8)}`, [to]: "Anonymous" },
  initiatedFromPostId: "p1",
  postContentPreview: null,
  lastMessage: "",
  lastMessageAt: serverTimestamp(),
  ...extra,
});

// ── Community ───────────────────────────────────────────────────────────────

test("signed-in people can read the feed, others cannot", async () => {
  await seed("posts/p1", post(ASHA));
  const feed = (db) => getDocs(query(collection(db, "posts"),
    where("communityId", "in", ["delhi"]), orderBy("createdAt", "desc"), limit(60)));
  await assertSucceeds(feed(as(RAVI)));
  await assertFails(feed(signedOut()));
});

test("you can post as yourself or anonymously", async () => {
  await assertSucceeds(setDoc(doc(as(ASHA), "posts/a"), post(ASHA)));
  await assertSucceeds(setDoc(doc(as(ASHA), "posts/b"),
    post(ASHA, { isAnonymous: true, authorHandle: "Anonymous" })));
});

test("you cannot post as someone else, or with made-up numbers or no text", async () => {
  const ref = doc(as(RAVI), "posts/p1");
  await assertFails(setDoc(ref, post(ASHA)));
  await assertFails(setDoc(ref, post(RAVI, { authorHandle: "u/asha-uid" })));
  await assertFails(setDoc(ref, post(RAVI, { sameCount: 99 })));
  await assertFails(setDoc(ref, post(RAVI, { content: "" })));
  await assertFails(setDoc(ref, post(RAVI, { content: "x".repeat(5001) })));
  await assertFails(setDoc(doc(signedOut(), "posts/p1"), post(ASHA)));
});

test("nobody can rewrite a post", async () => {
  await seed("posts/p1", post(ASHA));
  await assertFails(updateDoc(doc(as(RAVI), "posts/p1"), { content: "changed" }));
});

test("'experienced the same' counts each person once", async () => {
  await seed("posts/p1", post(ASHA));
  const db = as(RAVI);
  const react = () => {
    const batch = writeBatch(db);
    batch.set(doc(db, `posts/p1/experienced/${RAVI}`),
      { userId: RAVI, at: serverTimestamp() });
    batch.update(doc(db, "posts/p1"), { sameCount: increment(1) });
    return batch.commit();
  };
  const undo = () => {
    const batch = writeBatch(db);
    batch.delete(doc(db, `posts/p1/experienced/${RAVI}`));
    batch.update(doc(db, "posts/p1"), { sameCount: increment(-1) });
    return batch.commit();
  };
  await assertSucceeds(getDoc(doc(db, `posts/p1/experienced/${RAVI}`)));
  await assertSucceeds(react());
  await assertFails(react());
  await assertSucceeds(undo());
  await assertFails(updateDoc(doc(db, "posts/p1"), { sameCount: increment(1) }));
  await assertFails(getDoc(doc(as(MEERA), `posts/p1/experienced/${RAVI}`)));
});

test("you can comment as yourself only", async () => {
  await seed("posts/p1", post(ASHA));
  const send = (db, data) => {
    const batch = writeBatch(db);
    batch.set(doc(collection(db, "posts/p1/comments")), data);
    batch.update(doc(db, "posts/p1"), { commentCount: increment(1) });
    return batch.commit();
  };
  await assertSucceeds(send(as(RAVI), comment(RAVI)));
  await assertFails(send(as(RAVI), comment(ASHA)));
  await assertSucceeds(getDocs(query(collection(as(ASHA), "posts/p1/comments"),
    orderBy("createdAt"))));
});

// ── Chats ───────────────────────────────────────────────────────────────────

test("you can start a chat and see your own list", async () => {
  const db = as(RAVI);
  await assertSucceeds(setDoc(doc(db, "conversations/c1"), conversation(RAVI, ASHA)));
  await assertSucceeds(getDocs(query(collection(db, "conversations"),
    where("participantIds", "array-contains", RAVI), orderBy("lastMessageAt", "desc"))));
});

test("you cannot start a chat between other people or under another name", async () => {
  const ref = doc(as(MEERA), "conversations/c1");
  await assertFails(setDoc(ref, conversation(RAVI, ASHA)));
  await assertFails(setDoc(ref, conversation(MEERA, ASHA,
    { participantHandles: { [MEERA]: "u/ravi-uid", [ASHA]: "Anonymous" } })));
  await assertFails(setDoc(ref, conversation(MEERA, MEERA)));
});

test("only the two people in a chat can read and write it", async () => {
  await seed("conversations/c1", conversation(RAVI, ASHA));
  const send = (uid, sender = uid) => {
    const db = as(uid);
    const batch = writeBatch(db);
    batch.set(doc(collection(db, "conversations/c1/messages")),
      { conversationId: "c1", senderId: sender, text: "Hi", createdAt: serverTimestamp() });
    batch.update(doc(db, "conversations/c1"),
      { lastMessage: "Hi", lastMessageAt: serverTimestamp() });
    return batch.commit();
  };
  const read = (uid) => getDocs(query(
    collection(as(uid), "conversations/c1/messages"), orderBy("createdAt")));

  await assertSucceeds(send(RAVI));
  await assertSucceeds(send(ASHA));
  await assertSucceeds(read(ASHA));
  await assertFails(send(RAVI, ASHA));
  await assertFails(send(MEERA));
  await assertFails(read(MEERA));
  await assertFails(getDoc(doc(as(MEERA), "conversations/c1")));
  await assertFails(updateDoc(doc(as(RAVI), "conversations/c1"),
    { participantIds: [RAVI, MEERA] }));
});

// ── SOS ─────────────────────────────────────────────────────────────────────

const alert = { userId: ASHA, status: "active", responderCount: 0 };

test("a helper can accept an SOS exactly as the app does", async () => {
  await seed("alerts/a1", alert);
  const db = as(RAVI);
  const batch = writeBatch(db);
  batch.set(doc(db, "alerts/a1/responses/r1"), { alertId: "a1", responderId: RAVI });
  batch.set(doc(db, "connections/k1"),
    { alertId: "a1", victimId: ASHA, responderId: RAVI, status: "active" });
  batch.update(doc(db, "alerts/a1"),
    { responderCount: increment(1), status: "connected" });
  await assertSucceeds(batch.commit());

  await assertSucceeds(getDocs(query(collection(as(ASHA), "connections"),
    where("alertId", "==", "a1"), where("victimId", "==", ASHA),
    where("status", "==", "active"))));
});

test("a helper cannot close, move or reopen someone's SOS", async () => {
  await seed("alerts/a1", alert);
  await seed("alerts/over", { ...alert, status: "resolved" });
  const db = as(RAVI);
  await assertFails(updateDoc(doc(db, "alerts/a1"), { status: "resolved" }));
  await assertFails(updateDoc(doc(db, "alerts/a1"),
    { responderCount: increment(1), status: "connected", userId: RAVI }));
  await assertFails(updateDoc(doc(db, "alerts/over"),
    { responderCount: increment(1), status: "connected" }));
});

test("only the two people in an SOS chat can read it", async () => {
  await seed("connections/k1", { victimId: ASHA, responderId: RAVI });
  const send = (uid, sender = uid) => setDoc(
    doc(collection(as(uid), "connections/k1/messages")),
    { senderId: sender, text: "On my way", createdAt: serverTimestamp() });
  const read = (uid) => getDocs(query(
    collection(as(uid), "connections/k1/messages"), orderBy("createdAt")));

  await assertSucceeds(send(RAVI));
  await assertSucceeds(read(ASHA));
  await assertFails(send(RAVI, ASHA));
  await assertFails(send(MEERA));
  await assertFails(read(MEERA));
});
