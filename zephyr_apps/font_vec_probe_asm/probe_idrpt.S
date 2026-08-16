/* Debug: read ID three times, then VER */
	.global _start
	.section .text
	.align 2
_start:
	mrs	x1, sctlr_el3
	bic	x1, x1, #(1 << 0)
	bic	x1, x1, #(1 << 2)
	bic	x1, x1, #(1 << 12)
	msr	sctlr_el3, x1
	isb
	tlbi	alle3
	ic	iallu
	dsb	sy
	isb

	mov	x0, #0x80000000
	mov	x2, #0x00100000

	ldr	w1, [x0]
	str	w1, [x2]          /* +0 first ID */

	ldr	w1, [x0]
	str	w1, [x2, #4]      /* +4 second ID */

	ldr	w1, [x0]
	str	w1, [x2, #8]      /* +8 third ID */

	ldr	w1, [x0, #4]
	str	w1, [x2, #0xc]    /* +c VER */

	/* delay between */
	mov	x3, #100
1:	subs	x3, x3, #1
	b.ne	1b

	ldr	w1, [x0]
	str	w1, [x2, #0x10]   /* +10 fourth ID after delay */

	movz	w1, #0xA5A5
	movk	w1, #0xA5A5, lsl #16
	str	w1, [x2, #0x14]
	dsb	sy
2:	b	2b
