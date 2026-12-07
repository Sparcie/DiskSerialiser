{ This unit implements the YModem protocol for transferring data
- it is for sending data.

  Ymodem is pretty much an extension of Xmodem and shares much of the features
  It extends Xmodem by
- having a metadata packet describing the file to be sent.
- using crc16 exclusively
- can send packets containing 1k or 128 bytes of data

 Since Ymodem specifies the length in the first metadata packet it can
deal with data files not a multiple of 128. The last data packet still needs
to be either 128 or 1k with padding. The remote host can use the length to
figure out where to terminate the file. padding is the same as Xmodem -
either nulls (0) or Ctrl-Z

like the Xmodem unit, this uses the serial unit - so you need to open the
COM port there before initiating a transfer.

again disabling range checking and full boolean evaluation are needed in this unit.
}

{compile options for this unit}
{$R-}
{$B+}

unit ymodem;

interface

type
   packet128 = array[1..128] of byte;
   packet1k  = array[1..1024] of byte;
   fname     = string[12];

{ intiate a connection
  - waits for the receiver to send 'C' to indicate it is ready
  - sends a metadata packet with information about the file.
  returns true if successful
}
function initiate(filename :fname; l : longint):boolean;

{sends a 128 byte packet of data retransmitting if necessary
 returns true if successful }
function sendPacket128(p : packet128):boolean;

{sends a 1k byte packet of data retransmitting if necessary
returns true if successful. }
function sendPacket1k(p : packet1k):boolean;

{ cancels the transmission }
procedure cancel;

{ sends end of transmission to receiver. }
procedure endOfTransmission;

implementation

uses serial;

var block : byte;

const
   ack = $06; {acknowledge}
   nak = $15; {negative acknowledge }
   soh = $01; { start of header }
   eot = $04; { end of transmission }
   can = $18; { cancel }
   stx = $02; { Start of 1k packet }

{ calculate 16 bit CRC (128 bytes) }
function crc128(p : packet128): word;
var
   result : word;
   i,c	  : word; { loop counters }
begin
   result := 0;
   for i:= 1 to 128 do
   begin
      result := result xor ( word(p[i]) shl 8 );
      for c:= 1 to 8 do
	 if (result and $8000) > 0 then
	    result := (result shl 1) xor $1021
	 else
	    result := result shl 1;
   end;
   crc128 := result;
end;

{ calculate 16 bit CRC (1k bytes) }
function crc1k(p : packet1k): word;
var
   result : word;
   i,c	  : word; { loop counters }
begin
   result := 0;
   for i:= 1 to 1024 do
   begin
      result := result xor ( word(p[i]) shl 8 );
      for c:= 1 to 8 do
	 if (result and $8000) > 0 then
	    result := (result shl 1) xor $1021
	 else
	    result := result shl 1;
   end;
   crc1k := result;
end;


{ intiate a connection
  - waits for the receiver to send 'C' to indicate it is ready
  - sends a metadata packet with information about the file.
  returns true if successful
}
function initiate(filename : fname; l : longint):boolean;
var
   p    : packet128;
   i,c  : word; { loop counters }
   ch   : char; { incomming byte }
   s    : string; { for converting the length to a string. }
begin
   initiate := true;
   { first things first build the meta-data packet }
   { fill the packet with nulls }
   for i:= 1 to 128 do
      p[i] := 0;

   i:=1;
   for i:= 1 to length(filename) do
      p[i] := ord( filename[i] );

   c:= length(filename) + 1; { end of the filename in the packet }
   str( l , s); {convert length to string }
   s := s + ' '; {space character after the number}
   for i:= 1 to length(s) do
      p[i + c] := ord(s[i]);
   {set the block number to 0 to be the meta data block }
   block := 0;
   { Ok now we wait for an 'C' to send the metadata packet }
   i := 10; { timeout 10 seconds }
   while ((i>0) and (recvChar(ch))) do
      dec(i);

   {check if we got the right character }
   if ((i = 0) or not(ch='C')) then
   begin
      initiate := false;
      exit;
   end;

   {send the metadata packet }
   if not(sendPacket128(p)) then
   begin {if it fails }
      initiate := false;
      exit;
   end;

   { Ok now we wait for an 'C' - this tells use to send the data }
   i := 10; { timeout 10 seconds }
   while ((i>0) and (recvChar(ch))) do
      dec(i);

   {check if we got the right character }
   if ((i = 0) or not(ch='C')) then
   begin
      initiate := false;
      exit;
   end;
end;

{sends a 128 byte packet of data retransmitting if necessary
 returns true if successful }
function sendPacket128(p : packet128):boolean;
var
   crc	   : word;
   retry   : byte;
   done	   : boolean;
   timeout : byte;
   b	   : byte; {input from receiver}
   i	   : word; {loop counter}
   error   : boolean;
begin
   crc:= crc128(p);
   retry := 10;
   done := false;
   sendPacket128 := true;

   { retry loop - retry sending the packet until we get an ACK or an error 10 times}
   while ((retry > 0) and not(done)) do
   begin
      dec(retry);
      error := false; { variable to check for timeouts }
      { send the header }
      error := sendByte(soh);
      error := error or sendByte(block);
      error := error or sendByte(not(block));
      {send the data }
      for i:= 1 to 128 do
	 error := error or sendByte(p[i]);
      {send the CRC}
      error := error or sendByte(hi(crc));
      error := error or sendByte(lo(crc));

      if (error) then
      begin {we've had issues sending the data - we should probably cancel }
	 retry := 0;
	 { send two cancel signals }
         error := sendByte(can) or sendByte(can); { both the same byte! }
         sendPacket128 := false;
         exit;
      end;

      {check for a response from the receiver }
      b := 0;
      timeout := 3;
      while ((timeout>0) and recvByte(b)) do
	 dec(timeout);

      if b = ack then done:=true;
      if b = can then
      begin
	 { check for a second can signal (always two) }
	 if not(recvByte(b)) then
	    if b = can then
	       retry :=0; { transmission cancelled by remote host }
      end;
   end;
   { check if the packet got sent }
   if (( retry = 0) and not(done)) then
      sendPacket128 := false;
   { inc block counter }
   inc(block)
end;

{sends a 1k byte packet of data retransmitting if necessary
returns true if successful. }
function sendPacket1k(p : packet1k):boolean;
var
   crc	   : word;
   retry   : byte;
   done	   : boolean;
   timeout : byte;
   b	   : byte; {input from receiver}
   i	   : word; {loop counter}
   error   : boolean;
begin
   crc:= crc1k(p);
   retry := 10;
   done := false;
   sendPacket1k := true;

   { retry loop - retry sending the packet until we get an ACK or an error 10 times}
   while ((retry > 0) and not(done)) do
   begin
      dec(retry);
      error := false; { variable to check for timeouts }
      { send the header }
      error := sendByte(stx);
      error := error or sendByte(block);
      error := error or sendByte(not(block));
      {send the data }
      for i:= 1 to 1024 do
	 error := error or sendByte(p[i]);
      {send the CRC}
      error := error or sendByte(hi(crc));
      error := error or sendByte(lo(crc));

      if (error) then
      begin {we've had issues sending the data - we should probably cancel }
	 retry := 0;
         { send two cancel signals }
         error := sendByte(can) or sendByte(can);
         sendPacket1k := false;
         exit;
      end;

      {check for a response from the receiver }
      b := 0;
      timeout := 3;
      while ((timeout>0) and recvByte(b)) do
	 dec(timeout);

      if b = ack then done:=true;
      if b = can then
      begin
	 { check for a second can signal (always two) }
	 if not(recvByte(b)) then
	    if b = can then
	       retry :=0; { transmission cancelled by remote host }
      end;
   end;
   { check if the packet got sent }
   if (( retry = 0) and not(done)) then
      sendPacket1k := false;
   { inc block counter }
   inc(block)
end;

{ cancels the transmission }
procedure cancel;
var
   error : boolean;
begin
   error := sendByte(can) or sendByte(can);
end;

{ sends end of transmission to receiver. }
procedure endOfTransmission;
var
   error   : boolean;
   timeout : word;
   retry   : word;
   b	   : byte;
   p	   : packet128;
begin
   retry := 10;
   while (retry>0) do
   begin
      error := sendByte(eot);  
      timeout := 3;
      while ((timeout>0) and recvByte(b)) do
	 dec(timeout);

      if b = ack then retry := 1;
      dec(retry);
   end;
   {check to see if the receiver expects another file }
   {it will send C characters }
   timeout := 3;
   while ((timeout>0) and recvByte(b)) do
      dec(timeout);
   if b = ord('C') then
   begin
      for b:= 1 to 128 do
	 p[b] := 0;
      block := 0;
      if not(sendPacket128(p)) then
	 writeln('could not send batch termination packet');
   end;
   writeln('Ymodem session ended');
end;

begin
   block := 0;
end.
