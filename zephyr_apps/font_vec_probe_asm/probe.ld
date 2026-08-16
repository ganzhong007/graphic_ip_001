OUTPUT_FORMAT("elf64-littleaarch64")
ENTRY(_start)
SECTIONS
{
  . = 0x0;
  .text : { *(.text*) }
  .data : { *(.data*) }
  .bss  : { *(.bss*) }
}
