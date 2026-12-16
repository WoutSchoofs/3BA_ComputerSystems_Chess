# 3BA_ComputerSystems_Chess

The program loads its 25x25 piece masks from `assets\*.bmp` at startup. Each
asset is an uncompressed 8-bit indexed BMP with three palette entries and
pixel values 0 (transparent or square background), 1 (piece), and 2 (black
outline). Run `CHESS.EXE` from the project directory so the relative asset
paths resolve.

`TEXT.ASM` provides `draw_text(x, y, text, color)` for uppercase text, digits,
spaces, and basic punctuation in VGA mode 13h.

At startup, click the color selector to choose which player has White; the
other player gets Black. Start begins a game, and Exit or Escape closes the
program. Wins add one point and draws add half a point to each player's
score. Scores remain on the menu for the current run, and the menu returns
after each completed game.