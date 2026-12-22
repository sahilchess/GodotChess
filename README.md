<div align="center">

# GodotChess

chess built in godot 4. play the computer, a friend online, or someone next to you.

<a href="https://sahilchess.itch.io/godot-chess"><img width="280" alt="play it on itch.io" src="https://img.shields.io/badge/play_it_on-itch.io-FA5C5C?style=for-the-badge&logo=itchdotio&logoColor=white"></a>

runs in your browser, nothing to install

<a href="https://sahilchess.itch.io/godot-chess"><img width="45%" alt="the main menu" src="docs/menu.png"></a> <a href="https://sahilchess.itch.io/godot-chess"><img width="45%" alt="a game with the bishop's legal moves shown as dots" src="docs/game.png"></a>

<img alt="time spent on this project" src="https://hackatime.hackclub.com/api/v1/badge/U05D9BJD4UC/project/chess%20king%E2%99%9F%EF%B8%8F%F0%9F%91%91,CursedChess,GodotChess,sahilchess">

</div>

## how to play

click a piece to see its legal moves as dots, then click a dot to move. for a game with a friend, pick **play online**, then **create a room**, and send them the 4 letter code.

## features

**ways to play**
- the computer: easy, medium or hard, as either color
- online: quick match with a stranger or a room code for a friend, with rematches and reconnecting
- two players on the same screen

**all the rules**
- full legal move generation for every piece
- castling (kingside and queenside), en passant and pawn promotion
- check, checkmate and stalemate detection
- draw detection: fifty move rule, threefold repetition, insufficient material

## tech

- godot 4 / gdscript
- board state stored as an array of 64 ints, positive for white pieces, negative for black
- move legality checked by simulating each move and testing if it leaves the king in check
- the computer uses alpha-beta search with iterative deepening, spread across frames so it works on the web without threads
- online play is a small node.js websocket server that pairs players and relays moves. each client checks the moves it receives

## structure

- `scenes/` godot scenes
- `scripts/` gdscript logic
  - `chess_rules.gd` the rules, `chess_ai.gd` the computer, `chess.gd` the board on screen
  - `online.gd` server connection, `main.gd` runs the match, `menu.gd` menus
- `server/` online play server
- `tests/` checks for the rules and the computer
- `assets/` piece sprites and textures
- `docs/` screenshots for this readme
- `production/` final export stuff
- `addons/` godot wakatime

## online server

running from the editor uses `ws://localhost:8080`, so start a local server first:

```
cd server
npm install
npm start
```

exported games use `online/server_url` in `project.godot`. it has to start with `wss://`. `render.yaml` sets the server up on render.com.

## tests

```
godot --headless --path . --script tests/test_chess.gd
cd server && npm test
```
