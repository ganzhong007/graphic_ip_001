/* AArch64 probe: font_vec @ 0x80010000 -> DDR scratch @ 0x00100000 */
	.global _start
	.section .text
	.align 2
_start:
	mov	x0, #0x80010000
	mov	x2, #0x00100000

	ldr	w1, [x0]
	str	w1, [x2]

	ldr	w1, [x0, #4]
	str	w1, [x2, #4]

	ldr	w1, [x0, #0xc]
	str	w1, [x2, #8]

	movz	w1, #0xA5A5
	movk	w1, #0xA5A5, lsl #16
	str	w1, [x0, #0x54]
	dsb	sy
	ldr	w1, [x0, #0x54]
	str	w1, [x2, #0x18]

	mov	w1, #5
	str	w1, [x0, #8]
	dsb	sy

	mov	x3, #0x10000
1:	subs	x3, x3, #1
	b.ne	1b

	ldr	w1, [x0, #0xc]
	str	w1, [x2, #0xc]

	ldr	w1, [x0, #0x80]
	str	w1, [x2, #0x10]

	movz	w1, #0xA5A5
	movk	w1, #0xA5A5, lsl #16
	str	w1, [x2, #0x14]
	dsb	sy

2:	b	2b
