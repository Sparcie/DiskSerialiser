{ The main program in the disk serialiser project!

  This program will read the sectors from a hard drive
  using BIOS routines and will send the data to a remote host
  via serial port.

  I'm implementing four options for data transport.
  - Raw - just send the data as it is
  - Hex dump - data converted to Hexadecimal for display in a terminal.
  - Xmodem - better for reliable data transfer 
  - Ymodem - better overhead than Xmodem

  This program is really meant as a last resort to imaging a hard drive,
 also it was a nifty learning experience. }

program hdd2com;

uses disk, serial, xmodem, ymodem, crt;

const hex : array[0..15] of char = ( '0','1','2','3','4','5','6','7','8',
				    '9','A','B','C','D', 'E', 'F');

var
   {hard disk config }
   drive       : byte; { selected hard disk }
   geom	       : hdd; { hard drive geometry }
   sectorCount : longint;
   hddBytes    : longint;
   { com port config }
   comport  : word; { serial port (either 1 or 2) }
   baudidx  : byte; {index into baud selection arrays }
   flowctrl : byte; {flow control (see serial.pas)}
   { other connection parameters 8N1 are always set }
   { The protocl for sending the data
   0 - raw data
   1 - Hex dump (human/terminal friendly)
   2 - Xmodem (default)
   3 - Ymodem
   }
   protocol : byte;
   filename : string[12]; {for Ymodem metadata}
   

{ convert a byte to a string representation in Hexadecimal}
function hexB(b	: byte):string;
begin
   hexB := hex[(b and $f0) shr 4] + hex[b and $F];
end;

procedure initSerial;
begin
   if comport = 0 then
   begin
      writeln(' COM port not specified');
      halt(1);
   end;
   if comport = 1 then
   begin
      write('COM1 ', bauddesc[baudidx], ' 8N1 ');
      case flowctrl of
	0 : writeln('None');
	1 : writeln('Hardware');
	2 : writeln('Xon/Xoff');
      end;
      opencom(com1, com1irq, baudidx, 8, 0, flowctrl, false);
   end;
   if comport = 2 then
   begin
      write('COM2 ', bauddesc[baudidx], ' 8N1 ');
      case flowctrl of
	0 : writeln('None');
	1 : writeln('Hardware');
	2 : writeln('Xon/Xoff');
      end;
      opencom(com2, com2irq, baudidx, 8, 0, flowctrl, false);
   end;
   writeln;
end;

procedure commandLine;
var
   i,c	 : word; {loop counters}
   p     : string; { current parameter }
begin
   {label break;}
   {initialise some config so we know if a command line option was used}
   comport := 0;
   baudidx := 0;
   flowctrl := 1;
   protocol := 2;
   filename := 'hdd.img';
   drive :=0;
   geom.cylinders := 0;
   geom.heads := 0;
   geom.sectors := 0;
   
   i:= 1;
   while (i <= paramCount) do
   begin
      p := paramStr(i);
      {make it uppercase for easier matching - pascal can't do whole strings just a character at a time! }
      for c := 1 to length(p) do
	 p[c] := upcase(p[c]);
      { check for each command line options }
      { com port select }
      if p = 'COM1' then comport := 1;
      if p = 'COM2' then comport := 2;
      { baud selection }
      if p = '-B' then
      begin
	 inc(i);
	 if i > paramCount then goto break;
	 p := paramstr(i);
	 { look for the matching baud rate }
	 for c := 1 to 8 do
	    if bauddesc[c] = p then baudidx := c; 
      end;
      {flow control selection }
      if p = '-F' then
      begin
	 inc(i);
	 if i>paramCount then goto break;
	 p:= paramstr(i);
	 for c:= 1 to length(p) do
	    p[c] := upcase(p[c]);
	 if p = 'HARD' then flowctrl := 1; {default}
	 if p = 'SOFT' then flowctrl := 2;
	 if p = 'NONE' then flowctrl := 0;
      end;
      {protocol selection}
      if p = 'RAW' then protocol := 0;
      if p = 'HEX' then protocol := 1;
      if p = 'XMODEM' then protocol := 2;
      if p = 'YMODEM' then protocol := 3;
      { filename }
      if p = '-FILE' then
      begin
	 inc(i);
	 if i>paramCount then goto break;
	 p:= paramstr(i);
	 if length(p) <= 12 then filename:= p;
      end;
      { hard drive select, HDx where x is a value 0..F in hex
        defaults to drive 0 }
      if ((p[1] = 'H') and (p[2] = 'D') and (length(p) = 3)) then
      begin
	 for c:= 0 to 15 do
	    if hex[c] := p[3] then drive := c;
      end;
      { CHS addressing - in case probing doesn't work you should be able to specify }
      if p = '-C' then
      begin
 	 inc(i);
	 if i>paramCount then goto break;
	 p:= paramstr(i);
	 val(p, geom.cylinders, c);
	 if c <> 0 then
	    geom.cylinders := 0; {if there was an error converting the string. }
	 if geom.cylinders > 1024 then geom.cylinders := 0; { if the user input an invalid value }
	 if geom.cylinders > 0 then dec(geom.cylinders); {cylinder range is 0..cylcount - 1}
      end;
      if p = '-H' then
      begin
 	 inc(i);
	 if i>paramCount then goto break;
	 p:= paramstr(i);
	 val(p, geom.heads, c);
	 if c <> 0 then
	    geom.heads := 0; {if there was an error converting the string. }
	 if geom.heads > 0 then dec(geom.heads); {head range is 0..headcount - 1}
      end;
      if p = '-S' then
      begin
 	 inc(i);
	 if i>paramCount then goto break;
	 p:= paramstr(i);
	 val(p, geom.sectors, c);
	 if c <> 0 then
	    geom.sectors := 0; {if there was an error converting the string. }
	 if geom.sectors > 63 then geom.cylinders := 0; { if the user input an invalid value }
	 {sector range is 1..sectorcount }
      end;
      inc(i);
   end;
break:
   
end;


begin
   commandLine;
   initSerial;
end.
