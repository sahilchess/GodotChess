// room server for GodotChess. it pairs two players up and passes their moves along.
// it checks whose turn it is but not the chess rules: each game client checks
// every move it receives and refuses illegal ones.
//
// every message is one json object with a "t" (type):
//   from players: create, join {code}, quick, rejoin {code, token}, move {m, n},
//                 resign, rematch, leave, ping
//   to players:   waiting {code, token}, start {code, token, color, moves, resigned, opponent},
//                 move {m, n}, resigned {color}, opponent {online}, opponent_left,
//                 rematch_offer, error {reason}

import { createServer } from "node:http";
import { randomInt, randomUUID } from "node:crypto";
import { pathToFileURL } from "node:url";
import { WebSocketServer } from "ws";

const CODE_LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // no I or O, they look like 1 and 0
const MOVE = /^[a-h][1-8][a-h][1-8][nbrq]?$/;
const MAX_ROOMS = 5000;
const MAX_MOVES = 1000;
const MAX_MESSAGES_PER_10S = 60;

export function startServer({ port = 8080, graceMs = 60_000, heartbeatMs = 30_000 } = {}) {
  const rooms = new Map(); // code -> { code, open, players: [{ token, color, ws, timer, rematch }], moves, resigned }

  const http = createServer((request, response) => {
    response.writeHead(200, { "content-type": "text/plain" });
    response.end("godot chess server is running\n");
  });
  const wss = new WebSocketServer({ server: http, maxPayload: 1024 });

  const send = (player, message) => {
    if (player?.ws?.readyState === 1) player.ws.send(JSON.stringify(message));
  };
  const other = (room, player) => room.players.find((p) => p !== player);
  const fail = (ws, reason) => ws.send(JSON.stringify({ t: "error", reason }));

  function newCode() {
    let code;
    do {
      code = Array.from({ length: 4 }, () => CODE_LETTERS[randomInt(CODE_LETTERS.length)]).join("");
    } while (rooms.has(code));
    return code;
  }

  function seat(ws, room) {
    const player = { token: randomUUID(), color: null, ws, timer: null, rematch: false };
    room.players.push(player);
    ws.room = room;
    ws.player = player;
    return player;
  }

  function createRoom(ws, open) {
    if (rooms.size >= MAX_ROOMS) return fail(ws, "server_full");
    const room = { code: newCode(), open, players: [], moves: [], resigned: null };
    rooms.set(room.code, room);
    sendWaiting(room, seat(ws, room));
  }

  function sendWaiting(room, player) {
    send(player, { t: "waiting", code: room.code, token: player.token });
  }

  function sendStart(room, player) {
    send(player, {
      t: "start",
      code: room.code,
      token: player.token,
      color: player.color,
      moves: room.moves,
      resigned: room.resigned,
      opponent: other(room, player)?.ws != null,
    });
  }

  function joinRoom(ws, room) {
    const second = seat(ws, room);
    const first = other(room, second);
    const firstIsWhite = randomInt(2) === 0;
    first.color = firstIsWhite ? "w" : "b";
    second.color = firstIsWhite ? "b" : "w";
    room.open = false;
    for (const player of room.players) sendStart(room, player);
  }

  function removePlayer(room, player) {
    clearTimeout(player.timer);
    room.players = room.players.filter((p) => p !== player);
    if (player.ws) player.ws.room = player.ws.player = null;
    // nobody can take the empty seat, so the room only lives on for whoever is left
    if (room.players.length === 0) rooms.delete(room.code);
    else send(room.players[0], { t: "opponent_left" });
  }

  const handlers = {
    ping() {},

    create(ws) {
      createRoom(ws, false);
    },

    quick(ws) {
      for (const room of rooms.values()) {
        if (room.open && room.players[0]?.ws) return joinRoom(ws, room);
      }
      createRoom(ws, true);
    },

    join(ws, { code }) {
      const room = rooms.get(String(code).toUpperCase());
      if (!room) return fail(ws, "no_such_room");
      // a started game has colors, even after one player has left it
      if (room.players.length !== 1 || room.players[0].color) return fail(ws, "room_full");
      joinRoom(ws, room);
    },

    rejoin(ws, { code, token }) {
      const room = rooms.get(String(code));
      const player = room?.players.find((p) => p.token === token);
      if (!player) return fail(ws, "game_gone");
      clearTimeout(player.timer);
      if (player.ws) {
        // the old connection hasn't noticed it is dead yet
        player.ws.room = player.ws.player = null;
        player.ws.terminate();
      }
      player.ws = ws;
      ws.room = room;
      ws.player = player;
      if (!player.color) return sendWaiting(room, player);
      sendStart(room, player);
      if (room.players.length === 1) send(player, { t: "opponent_left" });
      else send(other(room, player), { t: "opponent", online: true });
    },

    move(ws, { m, n }) {
      const { room, player } = ws;
      if (!player?.color || room.resigned || room.players.length !== 2) return;
      const turn = room.moves.length % 2 === 0 ? "w" : "b";
      if (player.color !== turn || n !== room.moves.length || !MOVE.test(m)) return;
      if (room.moves.length >= MAX_MOVES) return;
      room.moves.push(m);
      send(other(room, player), { t: "move", m, n });
    },

    resign(ws) {
      const { room, player } = ws;
      if (!player?.color || room.resigned) return;
      room.resigned = player.color;
      for (const p of room.players) send(p, { t: "resigned", color: player.color });
    },

    rematch(ws) {
      const { room, player } = ws;
      if (!player?.color || room.players.length !== 2) return;
      player.rematch = true;
      if (!other(room, player).rematch) return send(other(room, player), { t: "rematch_offer" });
      room.moves = [];
      room.resigned = null;
      for (const p of room.players) {
        p.rematch = false;
        p.color = p.color === "w" ? "b" : "w";
      }
      for (const p of room.players) sendStart(room, p);
    },

    leave(ws) {
      if (ws.player) removePlayer(ws.room, ws.player);
    },
  };

  wss.on("connection", (ws) => {
    ws.room = null;
    ws.player = null;
    ws.alive = true;
    ws.messages = 0;
    ws.windowStart = Date.now();

    ws.on("pong", () => (ws.alive = true));
    ws.on("error", () => {});

    ws.on("message", (data) => {
      const now = Date.now();
      if (now - ws.windowStart > 10_000) {
        ws.windowStart = now;
        ws.messages = 0;
      }
      if (++ws.messages > MAX_MESSAGES_PER_10S) return ws.terminate();

      let message;
      try {
        message = JSON.parse(data);
      } catch {
        return;
      }
      if (!message || !Object.hasOwn(handlers, message.t)) return;
      const entering = ["create", "quick", "join", "rejoin"].includes(message.t);
      if (entering && ws.player) return;
      handlers[message.t](ws, message);
    });

    ws.on("close", () => {
      const { room, player } = ws;
      if (!player) return;
      // hold the seat for a while in case it was only a bad connection
      player.ws = null;
      player.timer = setTimeout(() => removePlayer(room, player), graceMs);
      send(other(room, player), { t: "opponent", online: false });
    });
  });

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.alive) {
        ws.terminate();
        continue;
      }
      ws.alive = false;
      ws.ping();
    }
  }, heartbeatMs);

  return new Promise((resolve) => {
    http.listen(port, () => {
      resolve({
        port: http.address().port,
        rooms,
        close() {
          clearInterval(heartbeat);
          for (const room of rooms.values()) for (const p of room.players) clearTimeout(p.timer);
          for (const ws of wss.clients) ws.terminate();
          return new Promise((done) => http.close(done));
        },
      });
    });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const server = await startServer({ port: Number(process.env.PORT) || 8080 });
  console.log(`godot chess server listening on port ${server.port}`);
}
