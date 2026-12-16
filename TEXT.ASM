IDEAL
P386
MODEL FLAT, C
ASSUME cs:_TEXT,ds:FLAT,es:FLAT,fs:FLAT,gs:FLAT

PUBLIC draw_text

INCLUDE "CHESS.INC"

CODESEG

; Draw a zero-terminated string in Mode 13h using a transparent 5x7 font.
; Supports uppercase letters, digits, spaces, and a small set of punctuation.
PROC draw_text
    ARG @@x:dword, @@y:dword, @@text:dword, @@color:dword
    USES ebx, ecx, edx, esi, edi

    ; ESI walks the zero-terminated string; EBX tracks the next glyph's X position.
    mov esi, [@@text]
    mov ebx, [@@x]
    mov eax, [@@y]
    ; A glyph is 7 pixels tall, so reject rows where the whole glyph would be off-screen.
    cmp eax, 0
    jl @@done
    cmp eax, SCRHEIGHT-7
    jg @@done

    @@next_character:
        movzx eax, [byte ptr esi]
        inc esi
        test eax, eax
        jz @@done

        ; Convert supported ASCII codes to indexes in font_5x7.
        ; Lowercase and unsupported punctuation fall through to the '?' glyph.
        cmp eax, 32
        je @@space
        cmp eax, 65
        jb @@check_digit
        cmp eax, 90
        jbe @@letter

    @@check_digit:
        cmp eax, 48
        jb @@check_punctuation
        cmp eax, 57
        jbe @@digit

    @@check_punctuation:
        ; Glyphs 37-41 are ?, ., !, :, and -; other unsupported characters use ?.
        cmp eax, 63
        je @@question_mark
        cmp eax, 46
        je @@period
        cmp eax, 33
        je @@exclamation
        cmp eax, 58
        je @@colon
        cmp eax, 45
        je @@hyphen
        mov eax, 37
        jmp @@draw_glyph

    @@letter:
        ; 'A' (65) maps to glyph 1; letters occupy glyph indexes 1 through 26.
        sub eax, 64
        jmp @@draw_glyph

    @@digit:
        ; '0' (48) maps to glyph 27, immediately after the alphabet.
        sub eax, 21
        jmp @@draw_glyph

    @@question_mark:
        mov eax, 37
        jmp @@draw_glyph
    @@period:
        mov eax, 38
        jmp @@draw_glyph
    @@exclamation:
        mov eax, 39
        jmp @@draw_glyph
    @@colon:
        mov eax, 40
        jmp @@draw_glyph
    @@hyphen:
        mov eax, 41

    @@draw_glyph:
        cmp ebx, 0
        jl @@skip_glyph
        ; Stop at the right edge rather than drawing a partially clipped glyph.
        cmp ebx, SCRWIDTH-5
        jg @@done
        ; Each glyph occupies seven bytes, one 5-bit row per byte.
        imul eax, eax, 7
        mov edx, offset font_5x7
        add edx, eax

        mov eax, [@@y]
        imul eax, eax, SCRWIDTH
        add eax, VMEMADR
        add eax, ebx
        mov edi, eax
        mov ecx, 7
        @@glyph_row:
            push ecx
            mov al, [byte ptr edx]
            inc edx
            mov ah, [byte ptr @@color]
            mov ecx, 5
            @@glyph_pixel:
                ; Test the five glyph bits from left to right; zero bits are transparent.
                test al, 10000b
                jz @@empty_pixel
                mov [edi], ah
            @@empty_pixel:
                shl al, 1
                inc edi
                loop @@glyph_pixel
            add edi, SCRWIDTH-5
            pop ecx
            loop @@glyph_row
        ; Advance five glyph pixels plus one pixel of inter-character spacing.
        add ebx, 6
        jmp @@next_character

    @@skip_glyph:
        ; Keep the same character spacing when a glyph starts left of the screen.
        add ebx, 6
        jmp @@next_character

    @@space:
        ; Spaces have no bitmap; they only advance the text cursor.
        add ebx, 6
        jmp @@next_character

    @@done:
    ret
ENDP draw_text

DATASEG
; Glyph order: blank, A-Z, 0-9, ?, ., !, :, and -.
font_5x7 db 0,0,0,0,0,0,0
         db 0Eh,11h,11h,1Fh,11h,11h,11h
         db 1Eh,11h,11h,1Eh,11h,11h,1Eh
         db 0Fh,10h,10h,10h,10h,10h,0Fh
         db 1Eh,11h,11h,11h,11h,11h,1Eh
         db 1Fh,10h,10h,1Eh,10h,10h,1Fh
         db 1Fh,10h,10h,1Eh,10h,10h,10h
         db 0Fh,10h,10h,17h,11h,11h,0Fh
         db 11h,11h,11h,1Fh,11h,11h,11h
         db 0Eh,04h,04h,04h,04h,04h,0Eh
         db 07h,02h,02h,02h,12h,12h,0Ch
         db 11h,12h,14h,18h,14h,12h,11h
         db 10h,10h,10h,10h,10h,10h,1Fh
         db 11h,1Bh,15h,15h,11h,11h,11h
         db 11h,19h,15h,13h,11h,11h,11h
         db 0Eh,11h,11h,11h,11h,11h,0Eh
         db 1Eh,11h,11h,1Eh,10h,10h,10h
         db 0Eh,11h,11h,11h,15h,12h,0Dh
         db 1Eh,11h,11h,1Eh,14h,12h,11h
         db 0Fh,10h,10h,0Eh,01h,01h,1Eh
         db 1Fh,04h,04h,04h,04h,04h,04h
         db 11h,11h,11h,11h,11h,11h,0Eh
         db 11h,11h,11h,11h,11h,0Ah,04h
         db 11h,11h,11h,15h,15h,15h,0Ah
         db 11h,11h,0Ah,04h,0Ah,11h,11h
         db 11h,11h,0Ah,04h,04h,04h,04h
         db 1Fh,01h,02h,04h,08h,10h,1Fh
         db 0Eh,11h,13h,15h,19h,11h,0Eh
         db 04h,0Ch,04h,04h,04h,04h,0Eh
         db 0Eh,11h,01h,02h,04h,08h,1Fh
         db 1Eh,01h,01h,0Eh,01h,01h,1Eh
         db 02h,06h,0Ah,12h,1Fh,02h,02h
         db 1Fh,10h,10h,1Eh,01h,01h,1Eh
         db 0Eh,10h,10h,1Eh,11h,11h,0Eh
         db 1Fh,01h,02h,04h,08h,08h,08h
         db 0Eh,11h,11h,0Eh,11h,11h,0Eh
         db 0Eh,11h,11h,0Fh,01h,01h,0Eh
         db 0Eh,11h,01h,02h,04h,00h,04h
         db 00h,00h,00h,00h,00h,0Ch,0Ch
         db 04h,04h,04h,04h,04h,00h,04h
         db 00h,0Ch,0Ch,00h,0Ch,0Ch,00h
         db 00h,00h,00h,1Fh,00h,00h,00h

END
