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

INCLUDE "DRAWB.INC"
INCLUDE "PLOGIC.INC"
INCLUDE "CHESS.INC"
INCLUDE "MOUSE.INC"

CODESEG

; Procedure from the FILEREAD example, used to load in the sprites from .bin files
PROC ReadFile
	ARG	 @@filepathptr: dword,@@dataptr: dword,@@noofbytes: dword 
	USES eax, ebx, ecx, edx, esi, edi
	
	; open file, get filehandle in AX
	mov al, 0 ; read only
	mov edx, [@@filepathptr]
	mov ah, 3dh
	int 21h
	
	mov  edx, offset openErrorMsg
	jc @@print_error ; carry flag is set if error occurs

	; read file data 
	mov bx, ax ; move filehandle to bx
	mov ecx, [@@noofbytes]
	mov edx, [@@dataptr]
	mov ah, 3fh
	int 21h

	mov  edx, offset readErrorMsg
	jc @@print_error
	
	; close file
	mov ah, 3Eh
	int 21h
	
	mov  edx, offset closeErrorMsg
	jc @@print_error
	ret

@@print_error:
	call setVideoMode, 03h
	mov  ah, 09h
	int  21h
	
	mov	ah,00h
	int	16h
	call terminateProcess	
ENDP ReadFile

PROC main
    ; Enable hardware interrupts and make string instructions process forward.
    sti
    cld

    ; Initialize ES to match the program's data-segment selector.
    push ds
    pop es
	
	call ReadFile, offset sprites_file, offset sprite_storage, SPRITE_FILE_SIZE
	call ReadFile, offset mouse_file, offset mouse_arrow, 120

    ; Check for a mouse driver before entering the mouse-controlled interface.
	call    mouse_present
    cmp     eax, 1
    jne     @@no_mouse

@@mouse_present:
    call setVideoMode, 13h

@@menu_loop:
    ; Redraw the menu only after its displayed content changes.
    cmp [menu_dirty], 1
    jne @@menu_poll_key
    call eraseMouse
    call draw_frontend, [player1_color], [score_player1], [score_player2], [last_result]
    mov [menu_dirty], 0

@@menu_poll_key:
    ; BIOS INT 16h/AH=01h checks for a queued key without consuming it.
    ; If one is present, AH=00h reads it; AL=27 is the Esc character.
    mov ah, 01h
    int 16h
    jz @@menu_poll_mouse
    mov ah, 00h
    int 16h
    cmp al, 27
    je @@exit_program

@@menu_poll_mouse:
    ; getMouseInput returns cursor coordinates in ECX/EDX and button bits in EBX.
    call getMouseInput
    call drawMouse, ecx, edx, 11
    test ebx, 1
    jz @@menu_button_up
    ; Process only the transition from released to pressed, not every held frame.
    cmp [left_button_down], 1
    je @@menu_loop
    mov [left_button_down], 1
    jmp @@menu_process_click

@@menu_button_up:
    mov [left_button_down], 0
    jmp @@menu_loop

@@menu_process_click:
    ; ECX/EDX hold the mouse X/Y coordinates. These four comparisons use
    ; half-open bounds so clicks on the right or bottom edge are outside.
    cmp ecx, MENU_START_BUTTON_X
    jb @@menu_check_exit
    mov eax, MENU_START_BUTTON_X + MENU_START_BUTTON_WIDTH
    cmp ecx, eax
    jae @@menu_check_exit
    cmp edx, MENU_START_BUTTON_Y
    jb @@menu_check_exit
    mov eax, MENU_START_BUTTON_Y + MENU_START_BUTTON_HEIGHT
    cmp edx, eax
    jae @@menu_check_exit

    call eraseMouse
    call resetChessBoard
    mov [current_color], 00010000b
    call initializeDrawTracking, [current_color]
    ; Clear selections and pending actions, but retain the match scores and color choice.
    mov [selected_flag], 0
    mov [selected_row], -1
    mov [selected_col], -1
    mov [board_dirty], 1
    mov [game_status], 0
    mov [game_status_dirty], 1
    mov [promotion_pending], 0
    mov [draw_offer_pending], 0
    mov [draw_offer_color], 0
    mov [last_result], 0
    jmp gameLoop

@@menu_check_exit:
    ; Test the Exit button using the same inclusive-start, exclusive-end bounds.
    cmp ecx, MENU_EXIT_BUTTON_X
    jb @@menu_check_color
    mov eax, MENU_EXIT_BUTTON_X + MENU_EXIT_BUTTON_WIDTH
    cmp ecx, eax
    jae @@menu_check_color
    cmp edx, MENU_EXIT_BUTTON_Y
    jb @@menu_check_color
    mov eax, MENU_EXIT_BUTTON_Y + MENU_EXIT_BUTTON_HEIGHT
    cmp edx, eax
    jae @@menu_check_color
    jmp @@exit_program

@@menu_check_color:
    ; Player color is encoded in bit 4; XOR toggles only that bit.
    cmp ecx, MENU_COLOR_BUTTON_X
    jb @@menu_loop
    mov eax, MENU_COLOR_BUTTON_X + MENU_COLOR_BUTTON_WIDTH
    cmp ecx, eax
    jae @@menu_loop
    cmp edx, MENU_COLOR_BUTTON_Y
    jb @@menu_loop
    mov eax, MENU_COLOR_BUTTON_Y + MENU_COLOR_BUTTON_HEIGHT
    cmp edx, eax
    jae @@menu_loop
    mov eax, 00010000b
    xor [player1_color], eax
    mov [menu_dirty], 1
    jmp @@menu_loop
	; Status values: 0 = normal, 1 = check, 2 = checkmate,
	; 3 = stalemate, 4 = draw accepted.
	gameLoop:
	; Recompute status only after a move changes the position; draw acceptance
	; sets status 4 directly and bypasses the normal position checks.
    cmp [game_status], 4
    je @@draw_agreed
    cmp [game_status_dirty], 1
    jne @@status_ready
    call getGameStatus, [current_color]
    mov [game_status], eax
    mov [game_status_dirty], 0
    cmp eax, 2
    je @@checkmate
    cmp eax, 3
    je @@stalemate
    call getDrawStatus
    cmp eax, 1
    je @@fifty_move_draw
    cmp eax, 2
    je @@repetition_draw
    cmp [game_status], 1
    jne @@status_ready
    mov [board_dirty], 1
    @@status_ready:

    ; BIOS INT 16h/AH=01h signals a queued key; checkQuit consumes it and exits on Esc.
	mov ah,01h
    int 16h
	jnz checkQuit
	
	cmp [board_dirty], 1
	jne @@board_ready
	; Redraw the board and overlays together so stale highlights are cleared.
    ; The mouse is erased first because its previous cursor image may overlap the board.
	call eraseMouse
	call draw_board, offset board
	cmp [game_status], 1
	jne @@no_check_highlight
	call draw_check_highlight, [checked_king_row], [checked_king_col]
	@@no_check_highlight:
	cmp [selected_flag], 1
	jne @@board_drawn
	call draw_move_highlight, offset movement
	@@board_drawn:
	cmp [promotion_pending], 1
	jne @@board_rendered
	call draw_promotion_menu, [promotion_color]
	@@board_rendered:
    ; Button state: 0 = offer draw, 1 = waiting, 2 = accept the opponent's offer.
	xor eax, eax
	cmp [draw_offer_pending], 1
	jne @@draw_button_state_ready
	mov eax, 1
	mov edx, [current_color]
	cmp edx, [draw_offer_color]
	je @@draw_button_state_ready
	mov eax, 2
	@@draw_button_state_ready:
	call draw_draw_button, eax
	mov [board_dirty], 0

	@@board_ready:
	; Poll mouse input and process only the edge of a new left-button press.
	
	checkClick:
		; Read the mouse and redraw its cursor each frame.
		call getMouseInput
		call drawMouse, ecx, edx, 11
		test ebx, 1
		jz @@left_button_up
		cmp [left_button_down], 1
		je gameLoop
		mov [left_button_down], 1
		jmp @@process_click

		@@left_button_up:
		mov [left_button_down], 0
		jmp gameLoop

		@@process_click:
		cmp [promotion_pending], 1
		je @@promotion_click

		; The first click stores the offering side. A later click accepts only
		; when current_color differs from draw_offer_color.
		cmp ecx, DRAW_BUTTON_X
		jb @@not_draw_button
		mov eax, DRAW_BUTTON_X + DRAW_BUTTON_WIDTH
		cmp ecx, eax
		jae @@not_draw_button
		cmp edx, DRAW_BUTTON_Y
		jb @@not_draw_button
		mov eax, DRAW_BUTTON_Y + DRAW_BUTTON_HEIGHT
		cmp edx, eax
		jae @@not_draw_button
		cmp [draw_offer_pending], 1
		jne @@offer_draw
		; Ignore a second click by the offering side; the opponent's click agrees.
		mov eax, [current_color]
		cmp eax, [draw_offer_color]
		je gameLoop
		mov [game_status], 4
		mov [game_status_dirty], 0
		jmp gameLoop

		@@offer_draw:
		mov eax, [current_color]
		mov [draw_offer_color], eax
		mov [draw_offer_pending], 1
		mov [board_dirty], 1
		jmp gameLoop

		@@not_draw_button:
		; Board coordinates are rotated relative to the screen coordinates.
		call calculateIndex, ecx, edx
		call getElement, ecx, edx
		
		; getElement returns 1 for an off-board square; empty squares cannot select a piece.
		cmp eax, 1
		je gameLoop
		
		cmp [selected_flag], 1
		je select_square
		
		; Reject pieces that do not belong to the side whose turn it is.
		mov esi, eax
		mov ebx, eax
		and ebx, 00010000b
		mov eax, ebx
		cmp eax, [current_color]
		jne gameLoop

		mov eax, esi
		call generatePieceMoves, eax, ebx, ecx, edx

		@@moves_ready:
		; Remove moves that would leave the moving side's king in check.
		call filterLegalMoves, ebx, ecx, edx
		; Save the selected square; movement now contains its legal destination map.
		mov [selected_flag], 1
		mov [selected_row], ecx
		mov [selected_col], edx
		mov [board_dirty], 1
		jmp gameLoop
		
		select_square:
			; A destination is valid only when its entry is set in the move map.
			call getMovementElem, ecx, edx
			cmp eax, 1
			jne stop_selection
			call moveElement, [selected_row], [selected_col], ecx, edx
			call getElement, ecx, edx
			mov esi, eax
			shr eax, 5
			cmp eax, 1
			jne @@commit_turn
			cmp [current_color], 00010000b
			jne @@black_promotion_rank
			cmp edx, 0
			jne @@commit_turn
			jmp @@start_promotion
		@@black_promotion_rank:
			cmp edx, 7
			jne @@commit_turn
		@@start_promotion:
			; Save the destination and moving side because the move is not finalized yet.
			mov [promotion_pending], 1
			mov eax, ecx
			mov [promotion_row], eax
			mov eax, edx
			mov [promotion_col], eax
			mov eax, [current_color]
			mov [promotion_color], eax
			; Pause turn completion until the player chooses a promotion piece.
			xor eax, eax
			mov [game_status], eax
			mov [board_dirty], 1
			jmp stop_selection
		@@commit_turn:
			; A move by the opponent declines a pending draw offer.
			cmp [draw_offer_pending], 1
			jne @@toggle_turn
			mov eax, [current_color]
			cmp eax, [draw_offer_color]
			je @@toggle_turn
			mov [draw_offer_pending], 0
			@@toggle_turn:
			; Toggle the side-to-move bit, record the resulting position, and refresh status.
			mov ebx, 00010000b
			xor [current_color], ebx
			call recordPosition, [current_color]
			mov [game_status_dirty], 1
			
			stop_selection:
				call clearMovement, 1
				mov [selected_flag], 0
				mov [board_dirty], 1
		
	jmp gameLoop

	; Promotion is deferred until the player chooses a piece in the sidebar.
	@@promotion_click:
		; Convert the click's vertical offset into one of four promotion choices.
		mov [promotion_mouse_y], edx
		cmp ecx, PROMOTION_MENU_X
		jb gameLoop
		mov eax, PROMOTION_MENU_X + PROMOTION_TILE_SIZE
		cmp ecx, eax
		jae gameLoop
		cmp edx, PROMOTION_MENU_Y
		jb gameLoop
        ; Divide the vertical offset by the spacing to get a tile index and gap offset.
		mov eax, [promotion_mouse_y]
		sub eax, PROMOTION_MENU_Y
		xor edx, edx
		mov ebx, PROMOTION_MENU_SPACING
		; DIV returns the option row in EAX and the offset within its 25-pixel tile in EDX.
		div ebx
		cmp eax, 4
		jae gameLoop
		cmp edx, PROMOTION_TILE_SIZE
		jae gameLoop
        ; Map the menu order (queen, rook, bishop, knight) to internal piece IDs.
		cmp eax, 0
		je @@choose_queen
		cmp eax, 1
		je @@choose_rook
		cmp eax, 2
		je @@choose_bishop
		jmp @@choose_knight
	@@choose_queen:
		mov eax, 5
		jmp @@promotion_selected
	@@choose_rook:
		mov eax, 2
		jmp @@promotion_selected
	@@choose_bishop:
		mov eax, 4
		jmp @@promotion_selected
	@@choose_knight:
		mov eax, 3
	@@promotion_selected:
		mov [promotion_piece_type], eax
		call promotePawn, [promotion_row], [promotion_col], [promotion_piece_type]
		mov [promotion_pending], 0
		; Promotion completes the deferred move, so now advance and record the turn.
		cmp [draw_offer_pending], 1
		jne @@promotion_toggle_turn
		mov eax, [current_color]
		cmp eax, [draw_offer_color]
		je @@promotion_toggle_turn
		mov [draw_offer_pending], 0
	@@promotion_toggle_turn:
		mov ebx, 00010000b
		xor [current_color], ebx
		call recordPosition, [current_color]
		mov [game_status_dirty], 1
		mov [board_dirty], 1
		jmp gameLoop

	@@checkmate:
    ; current_color is the side that was checkmated; invert it to find the winner.
    mov eax, [current_color]
    xor eax, 00010000b
    ; Compare the winner's color bit with Player 1's selected color.
    cmp eax, [player1_color]
    jne @@player2_wins
    ; A win adds two half-point units (1.0 displayed) to the winning player. (one point = 1.5
    mov eax, [score_player1]
    add eax, 2
    mov [score_player1], eax
    mov eax, offset result_player1_wins
    mov [last_result], eax
    jmp @@game_finished

@@player2_wins:
    mov eax, [score_player2]
    add eax, 2
    mov [score_player2], eax
    mov eax, offset result_player2_wins
    mov [last_result], eax
    jmp @@game_finished

@@stalemate:
@@draw_agreed:
@@fifty_move_draw:
@@repetition_draw:
    ; A draw adds one half-point unit (0.5 displayed) to each player.
    mov eax, [score_player1]
    inc eax
    mov [score_player1], eax
    mov eax, [score_player2]
    inc eax
    mov [score_player2], eax
    mov eax, offset result_draw
    mov [last_result], eax
    jmp @@game_finished

@@game_finished:
    ; Return to graphics mode and redraw the menu with the updated score/result.
    call eraseMouse
    call setVideoMode, 13h
    mov [menu_dirty], 1
    jmp @@menu_loop
	@@no_mouse:
		mov ah, 09h
		mov edx, offset msg_no_mouse
		int 21h
		mov ah, 00h
		int 16h
		call terminateProcess
	@@exit_program:
    call terminateProcess
	checkQuit:
	mov ah, 00h
	int 16h
	cmp al, 27 ; ESC
	jne gameLoop
	
	call terminateProcess
ENDP main

; -------------------------------------------------------------------
DATASEG
msg_no_mouse    db 'No mouse found!', 0dh, 0ah, '$'
openErrorMsg db "could not open file", 13, 10, '$'
readErrorMsg db "could not read data", 13, 10, '$'
closeErrorMsg db "error during file closing", 13, 10, '$'
msg_white_wins  db 'Checkmate! White wins.', 0dh, 0ah, 'Press any key to exit.$'
msg_black_wins  db 'Checkmate! Black wins.', 0dh, 0ah, 'Press any key to exit.$'
msg_stalemate   db 'Stalemate. The game is a draw.', 0dh, 0ah, 'Press any key to exit.$'
msg_fifty_move_draw db 'Draw by the 50-move rule.', 0dh, 0ah, 'Press any key to exit.$'
msg_repetition_draw db 'Draw by threefold repetition.', 0dh, 0ah, 'Press any key to exit.$'

msg_test    db 'Test $'

; Filepaths for sprites
sprites_file db "sprites.bin", 0
mouse_file db "mouse.bin", 0

current_color dd 00010000b

selected_flag db 0
selected_row dd -1
selected_col dd -1
board_dirty db 1
left_button_down db 0
game_status dd 0
game_status_dirty db 1
promotion_pending db 0
promotion_row dd 0
promotion_col dd 0
promotion_color dd 0
promotion_mouse_y dd 0
promotion_piece_type dd 0
draw_offer_pending dd 0
draw_offer_color dd 0

result_player1_wins db 'PLAYER 1 WINS',0
result_player2_wins db 'PLAYER 2 WINS',0
result_draw db 'DRAW',0

player1_color dd 00010000b
score_player1 dd 0
score_player2 dd 0
last_result dd 0
menu_dirty db 1

; -------------------------------------------------------------------
stack 100

END main
