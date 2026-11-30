;#############################################################################
;
;	IPEREDID V1.2.1 - Synthetic EDID provider TSR for DOS
;	by Marco Pistella (27/11/2026) - MIT License
;
;	Build:	TASM /m IPEREDID.ASM
;		TLINK /t IPEREDID.OBJ,IPEREDID.COM
;
;#############################################################################

	.386
CODE	SEGMENT USE16
	ASSUME	CS:CODE,DS:CODE,ES:CODE

	EDID_LEN		EQU	80h			; bytes per EDID block
	EDID_PARAS		EQU	EDID_LEN / 10h		; paragraphs per EDID block
	N_EDID			EQU	8h			; DDC controllers 0..7
	MAX_ARGS		EQU	3h			; argument pointers stored
	IPEREDID_ID1		EQU	4F3Eh			; AX: IperEDID request
	IPEREDID_ID2		EQU	4E24h			; BX: "are you installed?"
	IPEREDID_SIG		EQU	4912h			; BX of the reply (protocol signature)
	RES_ORG			EQU	5Ch			; the resident code runs at PSP:005Ch

	EL_ALREADY		EQU	1h
	EL_NOT_INSTALLED	EQU	2h
	EL_DOS_IO		EQU	3h
	EL_INVALID_EDID		EQU	4h
	EL_NO_MEMORY		EQU	5h
	EL_CANT_UNINSTALL	EQU	6h
	EL_NOT_HANDLED		EQU	7h
	EL_USAGE		EQU	8h

;	Work areas used only by the install/configuration program: they sit
;	above the file image (they take no space in the .COM) and never become
;	resident. The check at the end of the file makes sure that the image
;	does not reach them. The variables are not initialized: each one is
;	written before it is read.

	BUF_BASE		EQU	0900h
	args_buf		EQU	BUF_BASE		; 1 + MAX_ARGS * 2 bytes
	edid_controller		EQU	BUF_BASE + 8h		; byte
	edid_command		EQU	BUF_BASE + 9h		; byte
	res_segment		EQU	BUF_BASE + 0Ah		; word
	edid_buffer		EQU	BUF_BASE + 10h		; EDID_LEN + 1 bytes
	stack_top		EQU	BUF_BASE + 180h		; private stack
	LOADER_PARAS		EQU	(stack_top + 0Fh) SHR 4h	; size of the COM to keep

	ORG 	100h
	SAVID 	PROC

	jmp	install

;#############################################################################
;
;	RESIDENT IMAGE
;
;	It is assembled here, but the installer copies it to PSP:RES_ORG and it
;	runs there: all the absolute addresses (r_xxx) are therefore computed
;	relative to RES_ORG. The jumps are relative, so no fix-up is needed.
;
;#############################################################################

res_image:
res_old:
	DD	0				; previous INT 10h vector
res_bios:
	DB	0				; bit n=1: VESA BIOS 4F15h disabled (/A)
res_mon:
	DB	0				; bit n=1: monitor disabled (/B)
res_ovr:
	DB	0				; bit n=1: override active (/C)
res_seg:
	DW	N_EDID DUP (0)			; segment of the EDID block (0 = empty)
res_code:

	r_old			EQU	RES_ORG + (res_old - res_image)
	r_bios			EQU	RES_ORG + (res_bios - res_image)
	r_mon			EQU	RES_ORG + (res_mon - res_image)
	r_ovr			EQU	RES_ORG + (res_ovr - res_image)
	r_seg			EQU	RES_ORG + (res_seg - res_image)
	r_code			EQU	RES_ORG + (res_code - res_image)

h_entry:
	cmp	ax,4F15h
	je	h_ddc
	cmp	ax,IPEREDID_ID1
	jne	h_chain
	cmp	bx,IPEREDID_ID2
	jne	h_chain
	push	cs
	pop	es				; ES = resident segment
	mov	bx,IPEREDID_SIG
	jmp	short h_ok
h_chain:
	jmp	cs: dword ptr [r_old]		; the previous handler does the IRET
h_ddc:
	cmp	bl,1h				; only BL=0 (capabilities) and BL=1 (EDID)
	ja	h_chain
	cmp	cx,N_EDID - 1h			; only controllers 0..7
	ja	h_chain
	bt	cs: word ptr [r_bios],cx
	jc	h_iret				; AX=4F15h unchanged: not supported
	bt	cs: word ptr [r_mon],cx
	jc	h_fail				; AX=014Fh: no monitor
	bt	cs: word ptr [r_ovr],cx
	jnc	h_chain				; override off: the BIOS answers
	or	bl,bl
	jne	h_read
	mov	bx,103h				; BH=1 s per block, BL=3 DDC1+DDC2
	jmp	short h_ok
h_read:
	or	dx,dx				; only block 0 exists
	jne	h_fail
	push	ds
	push	si
	push	di
	push	cx
	mov	si,cx
	add	si,si
	mov	ds,cs: word ptr [si + r_seg]	; DS:0 = EDID of the controller
	xor	si,si
	mov	cx,EDID_LEN
	cld
	rep	movsb				; to the caller's ES:DI
	pop	cx
	pop	di
	pop	si
	pop	ds
h_ok:
	mov	ax,4Fh
	iret
h_fail:
	mov	ax,14Fh
h_iret:
	iret
res_end:

	KEEP_PARAS		EQU	(RES_ORG + (res_end - res_image) + 0Fh) SHR 4h

;#############################################################################
;
;	TRANSIENT PART (install, configure, status, uninstall)
;
;#############################################################################

install:
	mov	sp,stack_top
	mov	dx,OFFSET dos_message_1
	call	Print
	call	Get_Args			; SI = args_buf
	lodsb
	or	al,al
	je	go_install
	cmp	al,1h
	jne	test_command_2
	mov	si,ds: word ptr [si]
	lodsw
	cmp	ds: byte ptr [si],0h		; the argument must have 2 characters
	jne	help_iperedid
	and	ah,0DFh
	cmp	ax,('U' SHL 8h) + '/'
	je	do_uninstall
	cmp	ax,('S' SHL 8h) + '/'
	je	do_status
help_iperedid:
	mov	dx,OFFSET dos_message_4
	mov	al,EL_USAGE
	jmp	exit_msg
test_command_2:
	cmp	al,2h
	jne	help_iperedid
	lodsw
	xchg	ax,bx
	mov	ax,ds: word ptr [bx]
	or	ah,ah				; controller: a single digit
	jne	help_iperedid
	sub	al,'0'
	cmp	al,N_EDID - 1h
	ja	help_iperedid
	mov	ds: byte ptr [edid_controller],al
	lodsw
	xchg	ax,bx
	mov	ax,ds: word ptr [bx]
	cmp	al,'/'
	jne	load_edid
	and	ah,0DFh
	cmp	ah,'A'
	jb	help_iperedid
	cmp	ah,'C'
	ja	help_iperedid
	cmp	ds: byte ptr [bx+2],0h
	jne	help_iperedid
	mov	ds: byte ptr [edid_command],ah

;-----------------------------------------------------------------------------
;	<controller> /A | /B | /C : toggles a controller flag
;-----------------------------------------------------------------------------

	call	Need_Resident			; ES = resident segment
	mov	dx,OFFSET dos_message_10
	call	Print
	mov	al,ds: byte ptr [edid_controller]
	add	al,'0'
	call	Put_Char
	mov	dx,OFFSET dos_message_10a
	call	Print
	mov	ah,ds: byte ptr [edid_command]
	mov	cl,ds: byte ptr [edid_controller]
	mov	al,1h
	shl	al,cl				; AL = controller mask
	cmp	ah,'C'
	jne	valid_command
	movzx	bx,cl
	add	bx,bx
	cmp	es: word ptr [bx + r_seg],0h	; /C requires a loaded EDID
	jne	valid_command
	mov	dx,OFFSET dos_message_14
	mov	al,EL_NOT_HANDLED
	jmp	exit_msg
valid_command:
	mov	dx,OFFSET dos_message_13
	mov	bx,r_ovr
	cmp	ah,'C'
	je	exec_command
	mov	bx,r_bios
	mov	dx,OFFSET dos_message_11
	cmp	ah,'A'
	je	exec_command
	mov	bx,r_mon
	mov	dx,OFFSET dos_message_12
exec_command:
	xor	es: byte ptr [bx],al		; toggles the flag
	call	Print
	mov	dx,OFFSET dos_message_15
	test	es: byte ptr [bx],al
	jne	exit_ok_msg
	mov	dx,OFFSET dos_message_16
	jmp	exit_ok_msg

;-----------------------------------------------------------------------------
;	<controller> <file> : loads an EDID from a file
;-----------------------------------------------------------------------------

load_edid:
	push	bx				; pointer to the file name
	call	Need_Resident
	pop	dx
	mov	ds: word ptr [res_segment],es
	mov	ax,3D00h
	int	21h
	jnc	valid_io
fail_dos_io:
	mov	dx,OFFSET dos_message_18
	mov	al,EL_DOS_IO
	jmp	exit_msg
valid_io:
	xchg	ax,bx
	mov	ah,3Fh
	mov	cx,EDID_LEN + 1h		; one extra byte: detects files that are too long
	mov	dx,edid_buffer
	int	21h
	jc	fail_dos_io
	cmp	ax,EDID_LEN
	jne	fail_edid
	mov	ah,3Eh
	int	21h
	jc	fail_dos_io
	movzx	bx,ds: byte ptr [edid_controller]
	add	bx,bx
	mov	es,ds: word ptr [res_segment]
	mov	dx,es: word ptr [bx + r_seg]	; block already allocated?
	or	dx,dx
	jne	have_block
	call	Alloc_Block			; DX = segment of the new block
	jc	fail_memory
have_block:
	mov	es,dx
	xor	di,di
	mov	si,edid_buffer
	mov	cx,EDID_LEN
	cld
	pushf
	cli					; the TSR must not see a half-copied EDID
	rep	movsb
	popf
	movzx	bx,ds: byte ptr [edid_controller]
	mov	cx,bx
	add	bx,bx
	mov	es,ds: word ptr [res_segment]
	mov	es: word ptr [bx + r_seg],dx	; the block becomes visible only now
	mov	al,1h
	shl	al,cl
	or	es: byte ptr [r_ovr],al		; and the override is turned on
	mov	dx,OFFSET dos_message_20
	call	Print
	mov	al,ds: byte ptr [edid_controller]
	add	al,'0'
	call	Put_Char
	mov	dx,OFFSET dos_message_09
	jmp	exit_ok_msg
fail_edid:
	mov	dx,OFFSET dos_message_19
	mov	al,EL_INVALID_EDID
	jmp	exit_msg
fail_memory:
	mov	dx,OFFSET dos_message_23
	mov	al,EL_NO_MEMORY
	jmp	exit_msg

;-----------------------------------------------------------------------------
;	/S : status table
;-----------------------------------------------------------------------------

do_status:
	call	Need_Resident
	mov	dx,OFFSET dos_message_05
	call	Print
	xor	cx,cx				; CH stays 0: only CL is used
	mov	cl,8h				; 8 spaces and 58 dashes under the columns
	mov	al,' '
	call	Print_Rep
	mov	cl,58
	mov	al,'-'
	call	Print_Rep
	mov	dx,OFFSET dos_message_09
	call	Print
	xor	bx,bx				; BX = controller
status_row:
	mov	cl,17
	mov	al,' '
	call	Print_Rep
	mov	al,bl
	add	al,'0'
	call	Put_Char
	mov	si,bx
	add	si,si
	cmp	es: word ptr [si + r_seg],1h	; CF=1 if there is no block
	cmc					; CF=1: EDID loaded
	mov	cl,10
	call	Print_Cell
	bt	es: word ptr [r_ovr],bx
	mov	cl,9
	call	Print_Cell
	bt	es: word ptr [r_bios],bx
	mov	cl,13
	call	Print_Cell
	bt	es: word ptr [r_mon],bx
	mov	cl,16
	call	Print_Cell
	mov	dx,OFFSET dos_message_09
	call	Print
	inc	bx
	cmp	bx,N_EDID
	jb	status_row
	xor	al,al
	jmp	exit_ok

;-----------------------------------------------------------------------------
;	/U : uninstall
;-----------------------------------------------------------------------------

do_uninstall:
	call	Need_Resident
	mov	ds: word ptr [res_segment],es
	mov	ax,3510h
	int	21h				; ES:BX = current INT 10h vector
	cmp	bx,r_code
	jne	cant_uninstall
	mov	ax,es
	cmp	ax,ds: word ptr [res_segment]
	jne	cant_uninstall			; somebody hooked INT 10h after us
	mov	es,ds: word ptr [res_segment]
	push	ds
	lds	dx,es: dword ptr [r_old]
	mov	ax,2510h			; first detach from the chain...
	int	21h
	pop	ds
	mov	es,ds: word ptr [res_segment]
	xor	si,si
free_edid_blocks:
	mov	ax,es: word ptr [si + r_seg]
	or	ax,ax
	je	next_edid_block
	push	es
	mov	es,ax
	mov	ah,49h				; ...then free the EDID blocks...
	int	21h
	pop	es
	jc	cant_uninstall
next_edid_block:
	add	si,2h
	cmp	si,N_EDID * 2h
	jb	free_edid_blocks
	mov	ah,49h				; ...and finally the resident block
	int	21h
	jc	cant_uninstall
	mov	dx,OFFSET dos_message_22
	jmp	exit_ok_msg
cant_uninstall:
	mov	dx,OFFSET dos_message_21
	mov	al,EL_CANT_UNINSTALL
	jmp	exit_msg

;-----------------------------------------------------------------------------
;	install
;-----------------------------------------------------------------------------

go_install:
	call	Find_Resident
	je	err_already_installed
	push	cs
	pop	es				; ES=CS (the BIOS call might have changed it)
	mov	si,OFFSET res_image
	mov	di,RES_ORG
	mov	cx,res_end - res_image
	cld
	rep	movsb				; the resident part moves into the PSP
	mov	ax,3510h
	int	21h
	mov	ds: word ptr [r_old],bx
	mov	ds: word ptr [r_old + 2h],es
	mov	dx,r_code
	mov	ax,2510h
	int	21h
	mov	ax,ds: word ptr [2Ch]		; free the environment
	or	ax,ax
	je	no_environment
	mov	es,ax
	mov	ah,49h
	int	21h
	mov	ds: word ptr [2Ch],0h
no_environment:
	mov	dx,OFFSET dos_message_17
	call	Print
	mov	bx,4h				; close the inherited standard handles (4..0):
close_std_handles:
	mov	ah,3Eh				; a TSR would keep them open forever
	int	21h				; (with "IPEREDID > LOG.TXT" the log file
	dec	bx				; would stay open and never be closed)
	jns	close_std_handles
	mov	dx,KEEP_PARAS
	mov	ax,3100h			; stay resident for KEEP_PARAS paragraphs
	int	21h

Need_Resident:				; like Find_Resident, but without the resident
	call	Find_Resident			; ends with "Error 02" (does not return)
	jne	err_not_installed
	ret
err_already_installed:
	mov	dx,OFFSET dos_message_2
	mov	al,EL_ALREADY
	jmp	exit_msg
err_not_installed:
	mov	dx,OFFSET dos_message_3
	mov	al,EL_NOT_INSTALLED
	jmp	exit_msg
exit_ok_msg:
	xor	al,al
exit_msg:					; DX = message, AL = ERRORLEVEL
	call	Print
exit_ok:
	mov	ah,4Ch
	int	21h

;#############################################################################

;	Looks for the resident IperEDID.
;	Output: ZF=1 found, ES = resident segment; ZF=0 not found

Find_Resident:

;#############################################################################

	mov	ax,IPEREDID_ID1
	mov	bx,IPEREDID_ID2
	int	10h
	push	cs
	pop	ds				; safety: a BIOS must not change DS
	cmp	ax,4Fh
	jne	not_resident
	cmp	bx,IPEREDID_SIG
not_resident:
	ret

;#############################################################################

;	Allocates a DOS block for an EDID and makes the resident program its
;	owner, so that it is not freed when the program that created it ends.
;	Input:  [res_segment] = resident segment
;	Output: CF=0 DX = segment of the block; CF=1 not enough memory
;
;	The COM owns all the free memory: before allocating it shrinks itself
;	to its own size (the stack is already inside LOADER_PARAS). The block
;	is allocated "last fit", so it goes to the top of the memory and
;	leaves no holes.

Alloc_Block:

;#############################################################################

	push	cs
	pop	es
	mov	bx,LOADER_PARAS
	mov	ah,4Ah
	int	21h
	jc	alloc_failed
	mov	ax,5800h			; current allocation strategy
	int	21h
	jc	alloc_default			; DOS without INT 21h/58h: first fit
	push	ax
	mov	bx,ax
	xor	bh,bh
	and	bl,0FCh
	or	bl,2h				; last fit (high/low bits unchanged)
	mov	ax,5801h
	int	21h
	mov	bx,EDID_PARAS
	mov	ah,48h
	int	21h
	pop	bx				; BX = original strategy
	pushf
	push	ax
	mov	ax,5801h			; restore the strategy
	int	21h
	pop	ax
	popf
	jmp	short alloc_done
alloc_default:
	mov	bx,EDID_PARAS
	mov	ah,48h
	int	21h
alloc_done:
	jc	alloc_failed
	mov	dx,ax				; DX = segment of the block
	dec	ax
	mov	es,ax				; ES = MCB of the block
	mov	ax,ds: word ptr [res_segment]
	mov	es: word ptr [1h],ax		; owner = PSP of the resident program
	clc
	ret
alloc_failed:
	stc
	ret

;#############################################################################

;	Fills args_buf with the number of command line arguments (first byte,
;	it may exceed MAX_ARGS) followed by the pointers to the first MAX_ARGS
;	arguments. Arguments are separated by spaces or TABs and are terminated
;	with 0. Output: SI = args_buf. Requires ES = DS.

Get_Args:

;#############################################################################

	xor	bx,bx				; BX = number of arguments
	xor	dx,dx				; DL = 1 when inside an argument
	mov	di,args_buf + 1h
	mov	si,81h
	movzx	cx,ds: byte ptr [si-1h]
	cmp	cl,7Eh				; safety: the tail is at most 126 bytes
	jbe	scan_args
	mov	cl,7Eh
scan_args:
	jcxz	end_args
	lodsb
	dec	cx
	cmp	al,' '
	ja	arg_char
	or	dl,dl				; space, TAB or CR: separator
	je	scan_args
	mov	ds: byte ptr [si-1h],0h		; terminate the argument
	xor	dl,dl
	jmp	scan_args
arg_char:
	or	dl,dl
	jne	scan_args
	mov	dl,1h
	inc	bx
	cmp	bx,MAX_ARGS
	ja	scan_args
	lea	ax,[si-1h]
	stosw
	jmp	scan_args
end_args:
	or	dl,dl
	je	exit_get_args
	mov	ds: byte ptr [si],0h		; terminate the last argument
exit_get_args:
	mov	si,args_buf
	mov	ds: byte ptr [si],bl
	ret

;#############################################################################

;	DS:DX = '$'-terminated string. Preserves AX.

Print:

;#############################################################################

	push	ax
	mov	ah,9h
	int	21h
	pop	ax
	ret

;	AL = character. Preserves all registers.

Put_Char:
	push	ax
	push	dx
	mov	dl,al
	mov	ah,2h
	int	21h
	pop	dx
	pop	ax
	ret

;	Prints the character AL CX times (CX >= 1).

Print_Rep:
	call	Put_Char
	loop	Print_Rep
	ret

;	Status table cell: CF=1 "YES", CF=0 "NO", right-aligned in a field
;	CL characters wide.

Print_Cell:
	mov	dx,OFFSET dos_message_08
	jnc	cell_go
	mov	dx,OFFSET dos_message_07
cell_go:
	sbb	cl,0h				; CF=1: one more character
	sub	cl,2h				; spaces = width - 2 - CF
	mov	al,' '
	call	Print_Rep
	jmp	Print

dos_message_1:
	DB	'IperEDID V1.2.1 by M.Pistella (27/11/2026)',0Dh,0Ah,'$'
dos_message_2:
	DB	'Error 01: IperEDID already installed',0Dh,0Ah,'$'
dos_message_3:
	DB	'Error 02: IperEDID not installed',0Dh,0Ah,'$'
dos_message_4:
	DB	0Dh,0Ah,'Use: IperEDID.COM - Install IperEDID as TSR',0Dh,0Ah
	DB	'     IperEDID.COM <Controller [0..7]> <128 byte EDID binary file>',0Dh,0Ah
	DB	'     IperEDID.COM <Controller [0..7]> <Command: /A|B|C>',0Dh,0Ah
	DB	'     IperEDID.COM </S> - View status',0Dh,0Ah
	DB	'     IperEDID.COM </U> - Uninstall IperEDID',0Dh,0Ah,0Dh,0Ah
	DB	'Commands: A = Switch VESA BIOS 4F15h support',0Dh,0Ah
	DB	'          B = Switch monitor EDID support',0Dh,0Ah
	DB	'          C = Switch override IperEDID support',0Dh,0Ah,'$'
dos_message_05:
	DB	0Dh,0Ah,'Status: Controller Load EDID Override Disable BIOS Disable Monitor',0Dh,0Ah,'$'
dos_message_07:
	DB	'YES$'
dos_message_08:
	DB	'NO$'
dos_message_09:
	DB	0Dh,0Ah,'$'
dos_message_10:
	DB	'Controller: $'
dos_message_10a:
	DB	' - $'
dos_message_11:
	DB	'Vesa BIOS EDID support disabled:$'
dos_message_12:
	DB	'Monitor EDID support disabled:$'
dos_message_13:
	DB	'IperEDID override:$'
dos_message_14:
	DB 	'Not handled by IperEDID',0Dh,0Ah,'$'
dos_message_15:
	DB	' Yes',0Dh,0Ah,'$'
dos_message_16:
	DB	' No',0Dh,0Ah,'$'
dos_message_17:
	DB	'Installed',0Dh,0Ah,'$'
dos_message_18:
	DB	'Error 03: DOS I/O',0Dh,0Ah,'$'
dos_message_19:
	DB	'Error 04: Invalid EDID file',0Dh,0Ah,'$'
dos_message_20:
	DB	'EDID file loaded on controller $'
dos_message_21:
	DB	'Can''t uninstall IperEDID',0Dh,0Ah,'$'
dos_message_22:
	DB	'IperEDID uninstalled from memory',0Dh,0Ah,'$'
dos_message_23:
	DB	'Error 05: Not enough memory',0Dh,0Ah,'$'

image_end:

	IF	(image_end - res_image) GT (BUF_BASE - 103h)
	.ERR	<immagine troppo grande: aumentare BUF_BASE>
	ENDIF

	SAVID	ENDP
	CODE	ENDS
	END	SAVID
