import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import WebSocket from "ws";
import { startServer } from "../server.js";

let server;
before(async () => (server = await startServer({ port: 0, graceMs: 150 })));
after(() => server.close());

async function connect() {
  const ws = new WebSocket(`ws://localhost:${server.port}`);
  const inbox = [];
  const waiters = [];
  ws.on("message", (data) => {
    const message = JSON.parse(data);
    const waiter = waiters.shift();
    if (waiter) waiter(message);
    else inbox.push(message);
  });
  await new Promise((resolve, reject) => ws.on("open", resolve).on("error", reject));
  return {
    ws,
    send: (t, extra = {}) => ws.send(JSON.stringify({ t, ...extra })),
    async next(type) {
      const message =
        inbox.shift() ??
        (await new Promise((resolve, reject) => {
          const timer = setTimeout(() => reject(new Error(`no ${type} message came`)), 1000);
          waiters.push((m) => (clearTimeout(timer), resolve(m)));
        }));
      assert.equal(message.t, type, JSON.stringify(message));
      return message;
    },
    async nothing() {
      await new Promise((resolve) => setTimeout(resolve, 50));
      assert.deepEqual(inbox, []);
    },
  };
}

// returns [white, black], each with its start message
async function startGame() {
  const a = await connect();
  a.send("create");
  const { code } = await a.next("waiting");
  const b = await connect();
  b.send("join", { code: code.toLowerCase() });
  a.start = await a.next("start");
  b.start = await b.next("start");
  assert.notEqual(a.start.color, b.start.color);
  return a.start.color === "w" ? [a, b] : [b, a];
}

test("answers http health checks", async () => {
  const response = await fetch(`http://localhost:${server.port}/`);
  assert.equal(response.status, 200);
});

test("moves reach the other player, only in turn", async () => {
  const [white, black] = await startGame();
  black.send("move", { m: "e7e5", n: 0 });
  white.send("move", { m: "nonsense", n: 0 });
  white.send("move", { m: "e2e4", n: 5 });
  await white.nothing();
  await black.nothing();
  white.send("move", { m: "e2e4", n: 0 });
  assert.equal((await black.next("move")).m, "e2e4");
  black.send("move", { m: "e7e5", n: 1 });
  assert.equal((await white.next("move")).m, "e7e5");
});

test("bad codes and full rooms are refused", async () => {
  const [white] = await startGame();
  const c = await connect();
  c.send("join", { code: "????" });
  assert.equal((await c.next("error")).reason, "no_such_room");
  c.send("join", { code: white.start.code });
  assert.equal((await c.next("error")).reason, "room_full");
});

test("quick match pairs two strangers but never joins private rooms", async () => {
  const host = await connect();
  host.send("create");
  await host.next("waiting");
  const a = await connect();
  a.send("quick");
  await a.next("waiting");
  const b = await connect();
  b.send("quick");
  await a.next("start");
  await b.next("start");
  await host.nothing();
});

test("a dropped player can come back to the same game", async () => {
  const [white, black] = await startGame();
  white.send("move", { m: "d2d4", n: 0 });
  await black.next("move");
  white.ws.terminate();
  assert.equal((await black.next("opponent")).online, false);
  const again = await connect();
  again.send("rejoin", { code: white.start.code, token: white.start.token });
  const start = await again.next("start");
  assert.deepEqual(start.moves, ["d2d4"]);
  assert.equal(start.color, "w");
  assert.equal((await black.next("opponent")).online, true);
  black.send("move", { m: "d7d5", n: 1 });
  assert.equal((await again.next("move")).m, "d7d5");
});

test("a player who never comes back forfeits the seat", async () => {
  const [white, black] = await startGame();
  black.ws.terminate();
  await white.next("opponent");
  await white.next("opponent_left");
  const late = await connect();
  late.send("rejoin", { code: black.start.code, token: black.start.token });
  assert.equal((await late.next("error")).reason, "game_gone");
  late.send("join", { code: white.start.code });
  assert.equal((await late.next("error")).reason, "room_full");
  white.send("leave");
  await new Promise((resolve) => setTimeout(resolve, 50));
  assert.equal(server.rooms.has(white.start.code), false);
});

test("resigning ends the game and a rematch swaps colors", async () => {
  const [white, black] = await startGame();
  white.send("resign");
  assert.equal((await white.next("resigned")).color, "w");
  assert.equal((await black.next("resigned")).color, "w");
  black.send("move", { m: "e7e5", n: 0 });
  await white.nothing();
  white.send("rematch");
  await black.next("rematch_offer");
  black.send("rematch");
  assert.equal((await white.next("start")).color, "b");
  const start = await black.next("start");
  assert.equal(start.color, "w");
  assert.deepEqual(start.moves, []);
  assert.equal(start.resigned, null);
});

test("garbage doesn't crash it and flooding gets cut off", async () => {
  const a = await connect();
  for (const junk of ["{", "null", "[]", '{"t":"toString"}', '{"t":"move"}', '{"t":"join"}', '{"t":"rejoin"}']) a.ws.send(junk);
  await a.next("error");
  await a.next("error");
  const closed = new Promise((resolve) => a.ws.on("close", resolve));
  for (let i = 0; i < 100; i++) a.send("ping");
  await closed;
  await startGame();
});
