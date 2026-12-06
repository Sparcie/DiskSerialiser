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

procedure updateProgress(c : word; h,s:byte) ;
begin
   gotoxy(1,wherey);
   write(' C:',c,' H:',h,' S:',s,'   ');
end;


procedure sendRaw;
var
   sec   : sector; 
   c   : word;
   h,s : byte;
begin
   for c := 0 to geom.cylinders do
      for h := 0 to geom.heads do
	 for s := 1 to geom.sectors do
	 begin
	    updateProgress(c,h,s);
	    if not(readSector(drive, c,h,s,sec)) then
	    begin
	       writeln('IO error reading sector');
	       halt(1);
	    end;
	    if sendBlock(addr(sec), 512) then
	    begin
	       writeln('Timeout/error on serial port');
	       halt(1);
	    end;
	    if keypressed then
	       while keypressed do
		  if readkey = 'Q' then halt(0);
	 end;	  
end;


procedure sendHex;
var
   sec	: sector; {sector data }
   c	: word; {cylinders }
   h,s	: byte; {heads and sectors}
   i,z	: word;{loop counters}
   data	: string; { hexified data string}
begin
   for c := 0 to geom.cylinders do
      for h := 0 to geom.heads do
	 for s := 1 to geom.sectors do
	 begin
	    updateProgress(c,h,s);
	    if not(readSector(drive, c,h,s,sec)) then
	    begin
	       writeln('IO error reading sector');
	       halt(1);
	    end;
	    data := '';
	    for i:= 1 to 512 do
	    begin
	       data := data + ' ' + hexB(sec[i]);
	       if length(data) > 47 then { put sixteen bytes per line }
	       begin
		  data := data + char(13) + char(10);
		  for z := 1 to length(data) do
		     if sendChar(data[z]) then
		     begin
			writeln('Timeout/error on serial port');
			halt(1);
		     end;
                  data := '';
	       end;
	    end;
	    if keypressed then
	       while keypressed do
		  if readkey = 'Q' then halt(0);
	 end;	  
end;

procedure sendXmodem;
var
   c	 : word; {Cylidner address}
   h,s	 : byte; { head and sector address }
   chunk : byte; {which chunk of the sector we're sending}
   data	 : sector; { data from the drive }
   p	 : xmodem.packet; {packet to send to Xmodem}
begin
   if not(xmodem.initiate) then
   begin
      writeln('Xmodem handshake timout');
      halt(1);
   end;
   for c := 0 to geom.cylinders do
      for h := 0 to geom.heads do
	 for s := 1 to geom.sectors do
	    begin
	       updateProgress(c,h,s);
	       if not(readSector(drive, c,h,s,data)) then
	       begin
		  writeln('IO error reading sector');
		  halt(1);
	       end;
	       for chunk := 0 to 3 do
	       begin
		  move(data[(chunk * 128)+1], p, 128);
		  if not(xmodem.sendpacket(p)) then
		  begin
		     writeln('Xmodem Packet timeout');
		     halt(1);
		  end;		
	       end;
	       if keypressed then
		  while keypressed do
		     if readkey = 'Q' then
		     begin
			xmodem.cancel;
			writeln('Transmission cancelled');
			halt(0);
		     end;
	    end;
   xmodem.endOfTransmission;
   writeln('Xmodem completed');
end;

procedure sendYmodem;
var
   c	     : word; {cylinder address }
   h,s	     : byte; {head and sector address}
   data	     : sector; { data from drive }
   p128	     : ymodem.packet128; {small packet if we need it }
   p1k	     : ymodem.packet1k;  { packets for the bulk of the data }
   remaining : longint; {number of sectors left to send.}
begin
   {determine the size and check it's not too large }
   sectorCount := geom.sectors;
   sectorCount := sectorCount * (geom.heads + 1) * (geom.cylinders +1);
   {check if we can report the file size - have a cap of about 2GB}
   if (sectorCount > (Maxlongint div 512)) then
   begin
      writeln('Drive too big for Ymodem (>~2G)');
      halt(1);
   end;
   remaining := sectorCount;
   hddBytes := sectorCount * 512;
   writeln('Drive is:',hddBytes,' Bytes in ',sectorCount,' Sectors');
   if not(ymodem.initiate(filename, hddBytes)) then
   begin
      writeln('Ymodem handshake timeout');
      halt(1);
   end;
   {initial address }
   c := 0; h:=0; s:=1;
   { transmit the bulk of the data in 1k chunks }
   while remaining > 1 do
   begin
      { read first sector }
      if not(readSector(drive, c,h,s,data)) then
      begin
	 writeln('IO error reading sector');
	 halt(1);
      end;
      {copy into packet}
      move(data[1], p1k[1], 512);
      {update address}
      inc(s);
      if (s> geom.sectors) then
      begin
	 s := 1;
	 inc(h);
	 if (h>geom.heads) then
	 begin
	    h:=0;
	    inc(c);
	 end;
      end;
      { read second sector }
      if not(readSector(drive, c,h,s,data)) then
      begin
	 writeln('IO error reading sector');
	 halt(1);
      end;
      {copy into packet}
      move(data[1], p1k[513], 512);
      {update address}
      inc(s);
      if (s> geom.sectors) then
      begin
	 s := 1;
	 inc(h);
	 if (h>geom.heads) then
	 begin
	    h:=0;
	    inc(c);
	 end;
      end;
      {send the packet }
      if not(ymodem.sendPacket1k(p1k)) then
      begin
	 writeln('Ymodem packet timeout');
	 halt(1);
      end;
      if keypressed then
	 while keypressed do
	    if readkey = 'Q' then
	    begin
	       ymodem.cancel;
	       writeln('Transmission cancelled');
	       halt(0);
	    end;
      remaining := remaining - 2;
      gotoxy(1,wherey);
      writeln(' C:',c,' H:',h,' S:',s,' remaining sectors: ', remaining, '    ');
   end;
   {check if there is an odd sector to send by itself }
   if remaining = 1 then
   begin
      if not(readSector(drive, c,h,s,data)) then
      begin
	 writeln('IO error reading sector');
	 halt(1);
      end;
      { loop through all four 128 chunks and send in smaller packets }
      {we can use c as we don't need the CHS address anymore }
      for c:= 0 to 3 do
      begin
	 move(data[(c*128) + 1], p128, 128);
	 if not(ymodem.sendPacket128(p128)) then
	 begin
	    writeln('Ymodem 128byte packet timeout');
	    halt(1);
	 end;	 
      end;
   end;
   ymodem.endOfTransmission;
end;

{ probe the hard disk via BIOS}
procedure checkHdd;
begin
   if ((geom.cylinders=0) or (geom.heads =0) or (geom.sectors=0)) then
   begin { if any of the CHS values were invalid (or not entered by the user) }
      writeln('Probing drive ',drive,' via BIOS');
      probe(drive, geom);
   end;
   writeln('Cylinders:', geom.cylinders + 1);
   writeln('Head:', geom.heads + 1);
   writeln('Sectors:', geom.sectors);
end;

{initialise the serial port }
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

procedure printHelp;
begin
   writeln('hdd2com disk to serial utility.');
   writeln('command line options:');
   writeln(' com1                - select com1 ');
   writeln(' com2                - select com2 ');
   writeln(' -b [baud]           - baud rate for serial port');
   writeln(' -f [hard|soft|none] - flow control (hard as default)');
   writeln(' hdx                 - hard drive selection (x = 0..F)');
   writeln(' -c [cylinders]      - manual cylinder entry');
   writeln(' -h [heads]          - manual heads entry');
   writeln(' -s [sectors]        - manual sectors entry');
   writeln(' raw                 - send raw data');
   writeln(' hex                 - send terminal friendly hex data');
   writeln(' xmodem              - send data via xmodem');
   writeln(' ymodem              - send data via ymodem');
   writeln(' -file [filename]    - specify filename for ymodem');
   writeln;
   writeln(' If you do''nt specify CHS parameters it will attempt to probe');
   writeln(' the BIOS for the disk geometry');
   halt(1);
end;

procedure commandLine;
var
   i,c	 : word; {loop counters}
   p     : string; { current parameter }
label 1;
begin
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

   if paramcount = 0 then printHelp;
   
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
	 if i > paramCount then goto 1;
	 p := paramstr(i);
	 { look for the matching baud rate }
	 for c := 1 to 8 do
	    if bauddesc[c] = p then baudidx := c; 
      end;
      {flow control selection }
      if p = '-F' then
      begin
	 inc(i);
	 if i>paramCount then goto 1;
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
	 if i>paramCount then goto 1;
	 p:= paramstr(i);
	 if length(p) <= 12 then filename:= p;
      end;
      { hard drive select, HDx where x is a value 0..F in hex
        defaults to drive 0 }
      if ((p[1] = 'H') and (p[2] = 'D') and (length(p) = 3)) then
      begin
	 for c:= 0 to 15 do
	    if hex[c] = p[3] then drive := c;
      end;
      { CHS addressing - in case probing doesn't work you should be able to specify }
      if p = '-C' then
      begin
 	 inc(i);
	 if i>paramCount then goto 1;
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
	 if i>paramCount then goto 1;
	 p:= paramstr(i);
	 val(p, geom.heads, c);
	 if c <> 0 then
	    geom.heads := 0; {if there was an error converting the string. }
	 if geom.heads > 0 then dec(geom.heads); {head range is 0..headcount - 1}
      end;
      if p = '-S' then
      begin
 	 inc(i);
	 if i>paramCount then goto 1;
	 p:= paramstr(i);
	 val(p, geom.sectors, c);
	 if c <> 0 then
	    geom.sectors := 0; {if there was an error converting the string. }
	 if geom.sectors > 63 then geom.cylinders := 0; { if the user input an invalid value }
	 {sector range is 1..sectorcount }
      end;
      inc(i);
   end;
1:
   
end;


begin
   commandLine;
   initSerial;
   checkhdd;
   writeln;
   writeln(' Type Q to terminate transmission');
   writeln;
   case protocol of
     0 : sendRaw;
     1 : sendHex;
     2 : sendXmodem;
     3 : sendYmodem;
   end;
end.
