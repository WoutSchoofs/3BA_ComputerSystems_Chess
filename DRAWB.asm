; -------------------------------------------------------------------
; 80386
; 32-bit x86 assembly language
; TASM
;
; author:	David Blinder, Stijn Bettens
; date:		23/10/2018
; program:	Video mode 13h
; -------------------------------------------------------------------

IDEAL
P386
MODEL FLAT, C
ASSUME cs:_TEXT,ds:FLAT,es:FLAT,fs:FLAT,gs:FLAT
PUBLIC setVideoMode, terminateProcess, draw_board, draw_move_highlight, draw_check_highlight, draw_promotion_menu, draw_draw_button, draw_frontend

include "CHESS.INC"
include "PLOGIC.INC"
include "TEXT.INC"

; Video mode 13h framebuffer dimensions and board layout.
    TILESIDE EQU 25
    BOARD_ROW_BYTES EQU TILESIDE * SCRWIDTH                             ; 25 pixels * 320 bytes per scanline.
    BOARD_X_OFFSET EQU 60                                               ; Board origin inside the VGA framebuffer.
    NEXT_ROW_OFFSET EQU SCRWIDTH - TILESIDE                             ; 320 - 25, to advance from one tile row to the next.

; Color constants used by the board and sprite drawing code.
; These are the piece colors used in the sprite mask logic.
    BLACK_OUTLINE EQU 0

; Board colors
    BROWN_SQUARE EQU 6
    WHITE_SQUARE EQU 90
    BLUE_OUTLINE EQU 9
    RED_CHECK_OUTLINE EQU 12
    SIDEBAR_COLOR EQU 238
    PROMOTION_BORDER_COLOR EQU 14
    BUTTON_TEXT_COLOR EQU 15

; -------------------------------------------------------------------
CODESEG

; Set the video mode using the BIOS video interrupt.
PROC setVideoMode
    ARG @@VideoMode:byte
    mov al, [@@VideoMode]
    mov ah, 00h
    int 10h
    ret
ENDP setVideoMode

; Decode the piece type and select its VGA color from the board byte.
PROC getPieceAndColor
    ARG @@element:dword RETURNS esi, edi
    mov esi, [@@element]
    shr esi, 4
    test esi, 1
    jz @@black
    @@piece_is_white:
        mov edi, WHITE
        jmp @@end_getPieceAndColor
    @@black:
        mov edi, BLACK
    @@end_getPieceAndColor:
    shr esi, 1
    ret
ENDP getPieceAndColor

; Draw one 25x25 board tile.
; Mask values: 0 = checkerboard background, 1 = piece color, 2 = black outline.
PROC DRAW_SQUARE
    ARG  @@row:dword,@@column:dword, @@25X25array:dword, @@color:dword
    USES eax, ebx, ecx, edx, edi, esi

    ; Convert board coordinates to a byte offset in the framebuffer.
    ; Each board row is 25 pixels high and 320 pixels wide, so one row is
    ; 25 * 320 = 8000 bytes in VGA memory.
    mov edi, VMEMADR
    mov eax, [@@row]
    imul eax, eax, BOARD_ROW_BYTES
    add edi, eax
    add edi, BOARD_X_OFFSET
    mov eax, [@@column]
    imul eax, eax, TILESIDE
    add edi, eax

    ; Alternate tile colors by the sum of the board coordinates.
    mov bl, BROWN_SQUARE
    mov esi, [@@row]
    add esi, [@@column]
    test esi, 1
    jnz @@startpixelloops
    mov bl, WHITE_SQUARE

@@startpixelloops:
    mov edx, [@@25X25array]
    mov ecx, TILESIDE                                                   ; Number of rows still to paint in this tile.

@@rowloop:
    push ecx
    mov ecx, TILESIDE
@@columnloop:
    mov al, bl
    cmp [byte ptr edx], 1
    jb @@printpixel
    mov al, [byte ptr @@color]
    je @@printpixel
    mov al, BLACK_OUTLINE
@@printpixel:
    mov [edi], al
    inc edi
    inc edx
    loop @@columnloop
    pop ecx
    add edi, NEXT_ROW_OFFSET
    loop @@rowloop
    ret
ENDP DRAW_SQUARE

; Restore text mode and exit through DOS.
PROC terminateProcess
    USES eax
    call setVideoMode, 03h
    mov ax, 04C00h
    int 21h
    ret
ENDP terminateProcess

; Draw the current board and repaint both sidebars.
PROC draw_board
    ARG @@board_array:dword
    USES eax, ecx, ebx, edx, esi, edi

    ; The logical board is rotated 90 degrees on screen: rows map to X and
    ; columns map to Y. Repaint sidebars before drawing current overlays.
    ; Repaint the side bands so the previous mouse outline is erased
    ; even when it was outside the board.
    mov edi, VMEMADR
    mov ecx, SCRHEIGHT
    @@sideline_row:
        push ecx
        mov al, SIDEBAR_COLOR
        mov ecx, BOARD_X_OFFSET
        rep stosb
        add edi, TILESIDE * 8
        mov ecx, SCRWIDTH - BOARD_X_OFFSET - TILESIDE * 8
        rep stosb
        pop ecx
        loop @@sideline_row

    xor ebx, ebx
    @@rowloop:
    xor ecx, ecx
    @@columnloop:
        call getOffset, [@@board_array], ebx, ecx
        movzx eax, [byte ptr eax]
        call getPieceAndColor, eax
        call DRAW_SQUARE, ecx, ebx, [sprite_array+4*esi], edi
        inc ecx
        cmp ecx, 8
        jl @@columnloop
    inc ebx
    cmp ebx, 8
    jl @@rowloop
    ret
ENDP draw_board

; Draw a blue border around each set destination in the 64-byte move map.
PROC draw_move_highlight
   ARG possible_move_array:dword
   USES eax, ebx, esi, ecx, edx, edi
    mov esi, [possible_move_array]
    xor ebx, ebx

    @@check_square:
        cmp ebx, 64
        jae @@done
        cmp [byte ptr esi+ebx], 1
        jne @@next_square

        ; Convert this row-major board index to its board row and column.
        mov eax, ebx
        xor edx, edx
        mov ecx, 8
        div ecx

        mov edi, VMEMADR
        imul edx, edx, BOARD_ROW_BYTES
        add edi, edx
        add edi, BOARD_X_OFFSET
        imul eax, eax, TILESIDE
        add edi, eax
        mov al, BLUE_OUTLINE

        ; Draw the top edge, the two sides, and the bottom edge.
        mov ecx, TILESIDE
        rep stosb
        add edi, NEXT_ROW_OFFSET
        mov ecx, TILESIDE-2
    @@side_rows:
        mov [edi], al
        mov [byte ptr edi+TILESIDE-1], al
        add edi, SCRWIDTH
        loop @@side_rows

        mov ecx, TILESIDE
        rep stosb

    @@next_square:
        inc ebx
        jmp @@check_square

    @@done:
    ret
ENDP draw_move_highlight

PROC draw_check_highlight
    ARG @@row:dword, @@col:dword
    USES eax, ecx, edx, edi

    ; Draw a one-pixel red frame around the checked king's tile.
    mov edi, VMEMADR
    mov eax, [@@col]
    imul eax, eax, TILESIDE
    imul eax, eax, SCRWIDTH
    add edi, eax
    mov eax, [@@row]
    imul eax, eax, TILESIDE
    add edi, BOARD_X_OFFSET
    add edi, eax
    mov al, RED_CHECK_OUTLINE

    mov ecx, TILESIDE
    rep stosb
    add edi, NEXT_ROW_OFFSET
    mov edx, TILESIDE-2
    @@side_rows:
        mov [edi], al
        mov [byte ptr edi+TILESIDE-1], al
        add edi, SCRWIDTH
        dec edx
        jnz @@side_rows

    mov ecx, TILESIDE
    rep stosb
    ret
ENDP draw_check_highlight

PROC DRAW_PROMOTION_OPTION
    ARG @@x0:dword, @@y0:dword, @@sprite:dword, @@color:dword
    USES eax, ebx, ecx, edx, esi, edi

    mov edi, VMEMADR
    mov eax, [@@y0]
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, [@@x0]
    mov esi, [@@sprite]
    ; Zero mask pixels are transparent, preserving the sidebar behind the icon.
    mov ebx, TILESIDE
    @@rowloop:
        push ebx
        mov ecx, TILESIDE
        @@columnloop:
            mov al, [esi]
            inc esi
            test al, al
            jz @@next_pixel
            cmp al, 1
            je @@piece_pixel
            mov al, BLACK_OUTLINE
            jmp @@plot_pixel
        @@piece_pixel:
            mov al, [byte ptr @@color]
        @@plot_pixel:
            mov [edi], al
        @@next_pixel:
            inc edi
            loop @@columnloop
        pop ebx
        add edi, SCRWIDTH-TILESIDE
        dec ebx
        jnz @@rowloop

    mov edi, VMEMADR
    mov eax, [@@y0]
    dec eax
    imul eax, eax, SCRWIDTH
    add edi, eax
    mov eax, [@@x0]
    dec eax
    add edi, eax
    mov al, PROMOTION_BORDER_COLOR
    mov ecx, TILESIDE+2
    rep stosb
    add edi, SCRWIDTH-(TILESIDE+2)
    mov edx, TILESIDE
    @@border_sides:
        mov [edi], al
        mov [byte ptr edi+TILESIDE+1], al
        add edi, SCRWIDTH
        dec edx
        jnz @@border_sides
    mov ecx, TILESIDE+2
    rep stosb
    ret
ENDP DRAW_PROMOTION_OPTION

PROC draw_promotion_menu
    ARG @@color:dword
    USES ebx, eax

    mov ebx, BLACK
    cmp [@@color], 00010000b
    jne @@draw_choices
    mov ebx, WHITE
@@draw_choices:
    call DRAW_PROMOTION_OPTION, PROMOTION_MENU_X, PROMOTION_MENU_Y, offset queen_sprite, ebx
    mov eax, PROMOTION_MENU_Y + PROMOTION_MENU_SPACING
    call DRAW_PROMOTION_OPTION, PROMOTION_MENU_X, eax, offset rook_sprite, ebx
    mov eax, PROMOTION_MENU_Y + PROMOTION_MENU_SPACING * 2
    call DRAW_PROMOTION_OPTION, PROMOTION_MENU_X, eax, offset bishop_sprite, ebx
    mov eax, PROMOTION_MENU_Y + PROMOTION_MENU_SPACING * 3
    call DRAW_PROMOTION_OPTION, PROMOTION_MENU_X, eax, offset knight_sprite, ebx
    ret
ENDP draw_promotion_menu

; button_state: 0 = DRAW, 1 = WAIT for the other player, 2 = ACCEPT.
PROC draw_draw_button
    ARG @@button_state:dword
    USES eax, ebx, ecx, edx, edi

    ; Convert the button's top-left pixel to a VGA framebuffer address.
    mov edi, VMEMADR
    mov eax, DRAW_BUTTON_Y
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, DRAW_BUTTON_X
    mov al, SIDEBAR_COLOR
    mov ebx, DRAW_BUTTON_HEIGHT
    @@fill_button:
        push ebx
        mov ecx, DRAW_BUTTON_WIDTH
        rep stosb
        ; Move from the end of this row to the start of the next framebuffer row.
        add edi, SCRWIDTH-DRAW_BUTTON_WIDTH
        pop ebx
        dec ebx
        jnz @@fill_button

    ; Draw the border in a separate pass so the interior fill remains uniform.
    mov edi, VMEMADR
    mov eax, DRAW_BUTTON_Y
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, DRAW_BUTTON_X
    mov al, PROMOTION_BORDER_COLOR
    mov ecx, DRAW_BUTTON_WIDTH
    rep stosb
    add edi, SCRWIDTH-DRAW_BUTTON_WIDTH
    mov edx, DRAW_BUTTON_HEIGHT-2
    @@button_sides:
        mov [edi], al
        mov [byte ptr edi+DRAW_BUTTON_WIDTH-1], al
        add edi, SCRWIDTH
        dec edx
        jnz @@button_sides
    mov ecx, DRAW_BUTTON_WIDTH
    rep stosb

    cmp [@@button_state], 1
    je @@wait_label
    cmp [@@button_state], 2
    je @@accept_label
    call draw_text, DRAW_BUTTON_X + (DRAW_BUTTON_WIDTH-23)/2, DRAW_BUTTON_Y + (DRAW_BUTTON_HEIGHT-7)/2, offset draw_button_label, BUTTON_TEXT_COLOR
    jmp @@done
@@wait_label:
    call draw_text, DRAW_BUTTON_X + (DRAW_BUTTON_WIDTH-23)/2, DRAW_BUTTON_Y + (DRAW_BUTTON_HEIGHT-7)/2, offset wait_button_label, BUTTON_TEXT_COLOR
    jmp @@done
@@accept_label:
    call draw_text, DRAW_BUTTON_X + (DRAW_BUTTON_WIDTH-35)/2, DRAW_BUTTON_Y + (DRAW_BUTTON_HEIGHT-7)/2, offset accept_button_label, BUTTON_TEXT_COLOR

    @@done:
    ret
ENDP draw_draw_button

PROC draw_menu_button
    ARG @@x:dword, @@y:dword, @@width:dword, @@height:dword
    USES eax, ebx, ecx, edx, edi

    ; Fill each row, correcting STOSB's pointer advance to reach the next scanline.
    mov edi, VMEMADR
    mov eax, [@@y]
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, [@@x]
    mov ebx, [@@height]
    @@fill_rows:
        push ebx
        mov al, SIDEBAR_COLOR
        mov ecx, [@@width]
        rep stosb
        add edi, SCRWIDTH
        sub edi, [@@width]
        pop ebx
        dec ebx
        jnz @@fill_rows

    ; Recompute the start address for each border edge because the fill changed EDI.
    mov edi, VMEMADR
    mov eax, [@@y]
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, [@@x]
    mov al, PROMOTION_BORDER_COLOR
    mov ecx, [@@width]
    rep stosb

    mov edi, VMEMADR
    mov eax, [@@y]
    add eax, [@@height]
    dec eax
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, [@@x]
    mov ecx, [@@width]
    mov al, PROMOTION_BORDER_COLOR
    rep stosb

    mov edi, VMEMADR
    mov eax, [@@y]
    inc eax
    imul eax, eax, SCRWIDTH
    add edi, eax
    add edi, [@@x]
    mov al, PROMOTION_BORDER_COLOR
    mov edx, [@@height]
    sub edx, 2
    jbe @@done
    @@side_rows:
        mov [edi], al
        mov ecx, [@@width]
        dec ecx
        mov [edi+ecx], al
        add edi, SCRWIDTH
        dec edx
        jnz @@side_rows

    @@done:
    ret
ENDP draw_menu_button

PROC format_frontend_score
    ARG @@score:dword, @@text:dword
    USES ebx, ecx, edx, edi

    ; Scores are stored as half-points: 2 per win and 1 per draw.
    ; Divide by two to get the integer part and the 0-or-1 half-point remainder.
    mov eax, [@@score]
    xor edx, edx
    mov ebx, 2
    div ebx
    mov edi, [@@text]
    mov dh, dl
    shl dl, 2
    add dl, dh
    add dl, '0'
    ; Convert the remainder to the displayed fractional digit (0 or 5).
    mov [byte ptr edi+15], dl

    mov ebx, 10
    mov ecx, 4
    ; Repeated division extracts decimal digits right-to-left into the template.
    add edi, 13
    @@score_digits:
        xor edx, edx
        div ebx
        add dl, '0'
        mov [byte ptr edi], dl
        dec edi
        loop @@score_digits
    ret
ENDP format_frontend_score

PROC draw_frontend
    ARG @@player1_color:dword, @@score1:dword, @@score2:dword, @@last_result:dword
    USES eax, ebx, ecx, edi

    ; Clear the full 320x200 indexed-color framebuffer before drawing the menu.
    mov edi, VMEMADR
    mov ecx, SCRWIDTH * SCRHEIGHT
    mov al, BLACK
    rep stosb

    call draw_text, 145, 18, offset frontend_title, BUTTON_TEXT_COLOR
    ; A null last-result pointer means this is the initial menu with no result.
    cmp [@@last_result], 0
    je @@draw_scores
    call draw_text, 112, 42, [@@last_result], BUTTON_TEXT_COLOR

    @@draw_scores:
    call format_frontend_score, [@@score1], offset frontend_score1
    call format_frontend_score, [@@score2], offset frontend_score2
    call draw_text, 145, 56, offset frontend_score_label, BUTTON_TEXT_COLOR
    call draw_text, 112, 68, offset frontend_score1, BUTTON_TEXT_COLOR
    call draw_text, 112, 81, offset frontend_score2, BUTTON_TEXT_COLOR

    ; The selected color bit determines which player is shown as white.
    call draw_menu_button, MENU_COLOR_BUTTON_X, MENU_COLOR_BUTTON_Y, MENU_COLOR_BUTTON_WIDTH, MENU_COLOR_BUTTON_HEIGHT
    cmp [@@player1_color], 00010000b
    jne @@player2_is_white
    call draw_text, 115, 106, offset frontend_player1_white, BUTTON_TEXT_COLOR
    call draw_text, 115, 115, offset frontend_player2_black, BUTTON_TEXT_COLOR
    jmp @@draw_menu_buttons
@@player2_is_white:
    call draw_text, 115, 106, offset frontend_player2_white, BUTTON_TEXT_COLOR
    call draw_text, 115, 115, offset frontend_player1_black, BUTTON_TEXT_COLOR

    @@draw_menu_buttons:
    call draw_menu_button, MENU_START_BUTTON_X, MENU_START_BUTTON_Y, MENU_START_BUTTON_WIDTH, MENU_START_BUTTON_HEIGHT
    call draw_text, 92, 163, offset frontend_start, BUTTON_TEXT_COLOR
    call draw_menu_button, MENU_EXIT_BUTTON_X, MENU_EXIT_BUTTON_Y, MENU_EXIT_BUTTON_WIDTH, MENU_EXIT_BUTTON_HEIGHT
    call draw_text, 200, 163, offset frontend_exit, BUTTON_TEXT_COLOR
    call draw_text, 118, 135, offset frontend_color_hint, BUTTON_TEXT_COLOR
    ret
ENDP draw_frontend
    
; -------------------------------------------------------------------
DATASEG
    empty_sprite    db 625 dup (0)
    ; 0 is the background color for the square, 1 is the color of the piece, 2 is black (outline).

    king_sprite     db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,2,2,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,2,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,2,2,1,2,2,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,2,2,1,2,2,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,2,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0,0,0,0
                    db 0,0,0,0,0,2,1,1,1,2,1,2,1,2,1,2,1,1,1,2,0,0,0,0,0
                    db 0,0,0,0,2,1,1,2,2,1,1,2,1,2,1,1,2,2,1,1,2,0,0,0,0
                    db 0,0,0,2,1,1,2,2,1,1,2,2,1,2,2,1,1,2,2,1,1,2,0,0,0
                    db 0,0,2,1,1,2,0,2,1,2,0,2,1,2,0,2,1,2,0,2,1,1,2,0,0
                    db 0,0,2,1,2,0,0,2,1,2,0,2,1,2,0,2,1,2,0,0,2,1,2,0,0
                    db 0,0,2,1,1,2,0,2,1,2,0,2,1,2,0,2,1,2,0,2,1,1,2,0,0
                    db 0,0,0,2,1,1,2,2,1,1,2,2,1,2,2,1,1,2,2,1,1,2,0,0,0
                    db 0,0,0,0,2,1,1,2,2,1,1,2,1,2,1,1,2,2,1,1,2,0,0,0,0
                    db 0,0,0,0,0,2,1,1,1,1,2,2,2,2,2,1,1,1,1,2,0,0,0,0,0
                    db 0,0,0,0,2,2,2,2,2,2,2,1,1,1,2,2,2,2,2,2,2,0,0,0,0
                    db 0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0
                    db 0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0
                    db 0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0
                    db 0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    pawn_sprite     db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,2,2,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,1,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,1,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,2,2,2,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,2,2,1,1,1,2,2,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,2,2,2,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0
                    db 0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0
                    db 0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0
                    db 0,0,0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    rook_sprite     db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,2,2,2,0,0,0,2,2,2,2,2,0,0,0,2,2,2,0,0,0,0
                    db 0,0,0,0,2,1,1,2,2,2,1,1,1,1,1,2,2,2,1,1,2,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,0,2,2,1,1,1,1,1,1,1,1,1,1,1,2,2,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,2,2,1,1,1,1,1,2,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,2,2,2,2,2,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,2,2,1,2,2,2,1,1,1,2,2,2,1,2,2,0,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,2,2,2,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0
                    db 0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0
                    db 0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    knight_sprite   db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,2,1,2,2,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,2,1,1,1,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,1,2,2,1,1,1,1,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,2,0,0,2,2,1,1,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,2,0,0,0,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,2,2,1,1,1,1,1,2,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,2,2,1,1,1,2,2,2,2,2,1,1,1,2,2,0,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    bishop_sprite   db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,2,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,1,2,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,2,0,0,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,2,0,2,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,2,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,2,1,2,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,2,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,1,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,2,1,1,1,2,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,2,2,2,1,1,1,2,2,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,2,2,1,1,1,1,2,2,2,1,1,1,1,2,2,0,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    queen_sprite    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,0,0,0,0,2,1,2,0,0,0,0,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,2,0,2,0,0,2,0,0,2,0,2,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,2,1,2,0,2,0,2,1,2,1,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,2,1,1,1,1,2,2,2,1,1,1,1,2,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,2,1,1,1,2,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,2,2,2,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,1,1,1,1,1,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,2,2,1,1,1,2,2,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,2,2,2,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,1,1,1,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,2,2,1,1,1,2,2,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,2,1,1,2,2,2,1,1,2,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,2,2,1,1,1,1,1,1,1,2,2,0,0,0,0,0,0,0
                    db 0,0,0,0,0,2,2,1,1,2,2,1,1,1,2,2,1,1,2,2,0,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,2,2,2,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,2,0,0,0,0
                    db 0,0,0,0,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
                    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

    sprite_array dd offset empty_sprite, offset pawn_sprite, offset rook_sprite, offset knight_sprite, offset bishop_sprite, offset queen_sprite, offset king_sprite
    draw_button_label db 'DRAW',0
    wait_button_label db 'WAIT',0
    accept_button_label db 'ACCEPT',0
    frontend_title db 'CHESS',0
    frontend_score_label db 'SCORE',0
    frontend_score1 db 'PLAYER 1: 0000.0',0
    frontend_score2 db 'PLAYER 2: 0000.0',0
    frontend_player1_white db 'PLAYER 1: WHITE',0
    frontend_player2_white db 'PLAYER 2: WHITE',0
    frontend_player1_black db 'PLAYER 1: BLACK',0
    frontend_player2_black db 'PLAYER 2: BLACK',0
    frontend_start db 'START',0
    frontend_exit db 'EXIT',0
    frontend_color_hint db 'CLICK TO SWITCH',0
END
