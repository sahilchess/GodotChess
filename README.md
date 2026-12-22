# GodotChess

![s](https://hackatime.hackclub.com/api/v1/badge/U05D9BJD4UC/project/chess%20king%E2%99%9F%EF%B8%8F%F0%9F%91%91,CursedChess,GodotChess,sahilchess)
<br>
chess built in godot 4.

## features

- play the computer: easy, medium or hard, as either color
- play online: quick match with a stranger or a 4 letter room code for a friend, with rematches and reconnecting
- two players on the same screen
- full legal move generation for every piece
- castling (kingside and queenside)
- en passant
- pawn promotion
- check and checkmate detection
- stalemate detection
- draw detection: fifty move rule, threefold repetition, insufficient material

## how to play

[here](https://sahilchess.itch.io/godot-chess)
<img width="2500" height="auto" alt="image" src="https://github.com/user-attachments/assets/0ae066fd-1777-4db7-93ad-01a6f8b96942" />


open the link above. click a piece to see its legal moves as dots, click a dot to move. pick the computer, online or two players from the menu.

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
