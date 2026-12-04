{ This unit implements some simple disk routines for probing
  the BIOS to ask about the geometry and using the BIOS to read
disk sectors.

  because it uses BIOS routines it should support drives that can be
read via the BIOS. This includes MFM/RLL, ESDI, IDE, SCSI (with a compatible
adaptor), and some BIOS emulated flash and early SATA drives.

I'm only using CHS addressing so it is limited to ~8.5G. It could be extended
to support LBA drives. My objective is only to cover older smaller drives.

A simple rule of thumb - if MS-DOS can see it without a driver
and it can be read, then it should work.
}

unit disk;

interface

type
   hdd	= record
	     cylinders : word; {10 bits starting at 0}
	     heads     : byte; {8 bits starting at 0}
	     sectors   : byte; { 6 bits starting at 1 }
	  end;	       
   sector= array[1..512] of byte;

{ find the geometry of a disk }
procedure probe(d : byte; var g :hdd);

{reads a sector. - it's up to you to make sure the location
 of the sector is within the geometry of the drive
 returns false if there is in error (after some retries)}
function readSector(d : byte; cylinder: word; head,sector : byte; var data: sector):boolean;

implementation

{ find the geometry of a disk }
procedure probe(d : byte; var g :hdd);
var
   status,h,c,s : byte;
begin
   g.cylinders := 0;
   g.heads :=0;
   g.sectors :=0;
   d := d or $80; { hard drives start at $80 }
   asm {call the BIOS routine}
      mov AH, $08 {get drive parameters }
      mov DL, d   { drive number }
      {clear es:di - some BIOS's are buggy apparently}
      xor di,di
      mov es,di
      int $13 {call the BIOS }
      mov status, ah
      mov s, cl
      mov c, ch
      mov h, dh
   end;
   if status <> 0 then exit; { if status is non zero there is an error }
   g.heads := h;
   g.cylinders := c or ((s and $C0) shl 2);
   g.sectors := s and $3F;
end;

{reads a sector.}
function readSector(d :byte; cylinder: word; head,sector : byte; var data: sector):boolean;
var
   c,h,s  : byte;
   retry  : byte;
   status : byte;
begin
   readSector := true;
   h:= head;
   c:= cylinder and $FF;
   s:= sector or ((cylinder and $300) shr 2);
   d := d or $80; { add bit to indicate it's a hard drive }
   retry := 5; {number of retries}
   while retry > 0 do
   asm
      {set up ES:BX as pointer }
      les bx, data {use this as it's a var parameter }
      mov ah, $02 {read sector function }
      mov al, 1   {read one sector }
      mov ch, c   { low 8bits of cylinder }
      mov cl, s   { sector and high two cylinder bits }
      mov dh, h   { heads }
      mov dl, d   { drive selector }
      int $13     {call the BIOS sector read}
      jnc @success
      {decrement retry count }
      dec retry
      mov status, ah
      {do a drive reset - to hopefully have a better chance or reading}
      xor ah,ah {set ah = 00 }
      mov dl,d
      int $13  { call the BIOS drive reset }      
      jmp @endloop
      @success:
      mov retry, 00
      mov status, 00
      @endloop:
   end;
   if status <> 0 then
      readSector := false;
end;

end.
